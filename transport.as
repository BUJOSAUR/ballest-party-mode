// Reliable addressed streams over the Manager's authenticated lobby messages.
// Each remote participant has independent sequencing, acknowledgements and blob state.
class PartyLink {
    string id, version, kind, hash, blob;
    int length=0, tx=1, rx=1, pendingAck=0;
    // seen: last H7 hello (lobby compatibility). heard: last message of any kind (liveness).
    double seen=-100, heard=-100, sent=-100, outstanding=-1;
    array<string> queue;
}
array<PartyLink@> links;
int transferEpoch=0;
array<int> observedReplayChunks(16);
PartyLink@ Link(const string &in id) {
    for(uint i=0;i<links.length();i++) if(links[i].id==id) return links[i];
    return null;
}
void ResetTransport() { links.resize(0); transferEpoch=0; }
void AdvanceTransferEpoch() {
    transferEpoch++;
    for (uint i=0;i<links.length();i++) {
        PartyLink@ link=links[i];
        link.queue.resize(0); link.tx=1; link.rx=1; link.pendingAck=0;
        link.kind=""; link.blob=""; link.length=0; link.hash="";
        link.sent=-100; link.outstanding=-1;
    }
}
bool TransportIdle() {
    for(uint i=0;i<links.length();i++) if(links[i].queue.length()>0) return false;
    return true;
}
void Enqueue(const string &in message) {
    for(uint i=0;i<links.length();i++) {
        if(links[i].queue.length()>=16000 || message.length()>700) {Abort("Party message queue is full.");return;}
        links[i].queue.insertLast(message);
    }
}
bool SendBlob(const string &in kind,const string &in text) {
    string packed=Data::Pack(text);
    if(packed=="" || packed.length()>1500000) return false;
    Enqueue("B|"+session+"|"+roundNumber+"|"+kind+"|"+packed.length()+"|"+Data::Digest(text));
    // 640-byte chunks remain under the host's 768-byte payload ceiling after
    // addressing and sequencing, with fewer acknowledged round trips.
    for(uint offset=0;offset<packed.length();offset+=640) Enqueue("C|"+offset+"|"+packed.substr(offset,640));
    Enqueue("E");
    return phase!=STOPPED;
}
void Logical(PartyLink@ link,const string &in message) {
    array<string>@ p=message.split("|");
    if(p[0]=="B") {
        if(p.length()!=6 || p[1]!=session || link.kind!="" || (p[3]!="P" && p[3]!="R") || p[4].findFirstNotOf("0123456789")>=0 || p[4].length()>7 || parseInt(p[4])<1 || parseInt(p[4])>1500000 || p[5].length()!=64) {PeerFault(link.id,"Invalid party transfer.");return;}
        link.length=parseInt(p[4]);link.hash=p[5];link.blob="";
        // A blob from an earlier round is still read to its end to keep the stream aligned, then dropped.
        link.kind=parseInt(p[2])==roundNumber?p[3]:"-";
        return;
    }
    if(p[0]=="C") {
        if(p.length()!=3 || link.kind=="" || parseInt(p[1])!=int(link.blob.length()) || link.blob.length()+p[2].length()>uint(link.length)) {PeerFault(link.id,"Party data arrived out of order.");return;}
        link.blob+=p[2];
        if (phase==RACING && link.kind=="R") raceTransferProgress=Host::Time();
        return;
    }
    if(p[0]=="E") {
        if(p.length()!=1 || link.kind=="" || link.blob.length()!=uint(link.length)) {PeerFault(link.id,"Incomplete party data.");return;}
        string kind=link.kind;
        if(kind=="-") {link.kind="";link.blob="";return;}
        string raw=Data::Unpack(link.blob);link.kind="";link.blob="";
        if(raw=="" || Data::Digest(raw)!=link.hash) {PeerFault(link.id,"Party data could not be verified.");return;}
        GroupBlob(link.id,kind,raw);return;
    }
    GroupControl(link.id,p);
}
bool FutureRound(const string &in logical) {
    if (!sessionActive) return false;
    array<string>@ q=logical.split("|");
    if (q.length()<3 || q[0]=="C" || q[0]=="E" || q[1]!=session) return false;
    if (q[2].length()==0 || q[2].length()>3 || q[2].findFirstNotOf("0123456789")>=0) return false;
    return parseInt(q[2])>roundNumber;
}
void ReceiveTransport() {
    string from,message;
    while(Together::NextPluginMessage(from,message)) {
        PartyLink@ link=Link(from);if(link is null || from==Together::OwnId()) continue;
        link.heard=Host::Time();
        array<string>@ p=message.split("|");
        if(p.length()==2 && p[0]=="H7") {link.version=p[1];link.seen=Host::Time();continue;}
        if(p[0]=="H9") {ReceiveHeartbeat(from,p);continue;}
        if(p[0]=="V7") {ReceiveDraft(from,message,p);continue;}
        if(p.length()<4 || p[2]!=""+transferEpoch) continue;
        if (Hosting() && (phase==RACING || phase==REPLAY_LOADING) &&
            p.length()==7 && p[0]=="D8" && p[4]=="C" && Index(p[1])>=0) {
            int stream=Index(from)*4+Index(p[1]);
            int sequence=int(parseInt(p[3]));
            if (stream>=0 && stream<16 && sequence>observedReplayChunks[stream]) {
                observedReplayChunks[stream]=sequence;
                raceTransferProgress=Host::Time();
            }
        }
        if(p[1]!=Together::OwnId()) continue;
        if(p[0]=="A8" && p.length()==4) {
            if(link.queue.length()>0 && parseInt(p[3])==link.tx) {link.queue.removeAt(0);link.tx++;link.sent=-100;link.outstanding=-1;}
            continue;
        }
        if(p[0]!="D8" || p.length()<5 || phase==STOPPED) continue;
        int sequence=parseInt(p[3]);if(sequence<1 || sequence>link.rx) continue;
        string logical=message.substr(p[0].length()+p[1].length()+p[2].length()+p[3].length()+4);
        // A faster peer can reach the next round first. Leave its message unacknowledged
        // until this client gets there; the sender keeps retrying it.
        if(sequence==link.rx && FutureRound(logical)) continue;
        if (sequence>link.pendingAck) link.pendingAck=sequence;
        if(sequence!=link.rx) continue;
        link.rx++;
        Logical(link,logical);
        if(phase==STOPPED) return;
    }
}
void PumpTransport() {
    double now=Host::Time();
    // ACKs and payloads share the same Manager rate limit. Retry an ACK
    // first if the previous frame had no room to send it.
    for (uint i=0; i<links.length(); i++) {
        PartyLink@ link=links[i];
        if (link.pendingAck==0) continue;
        if (!Together::SendPluginMessage("A8|"+link.id+"|"+transferEpoch+"|"+link.pendingAck)) return;
        link.pendingAck=0;
    }
    for(uint i=0;i<links.length();i++) {
        PartyLink@ link=links[i];if(link.queue.length()==0) continue;
        if(phase!=RACING && link.outstanding>=0 && now-link.outstanding>90) {PeerFault(link.id,"A participant stopped responding.");return;}
        // A newly acknowledged chunk can go immediately. Space out retries
        // so an in-flight packet cannot monopolize lobby message capacity.
        if(now-link.sent<0.45) continue;
        if(Together::SendPluginMessage("D8|"+link.id+"|"+transferEpoch+"|"+link.tx+"|"+link.queue[0])) {link.sent=now;if(link.outstanding<0) link.outstanding=now;}
    }
}
