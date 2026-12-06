class Participant {
    string id,name,piece,replay,readyHash,pendingFinish;
    bool departed=false, unverified=false, resultsReceived=false;
    bool placed=false,previewed=false,ready=false,terminal=false,replayReady=false,done=false,skip=false;
    bool raceSkipVote=false,skippedRace=false;
    double finish=-1;
    int ghost=-1;
    int replayBall=0;
    double replayDuration=0;
    int draftSequence=0, draftShape=0, draftObject=-1;
    double draftSeen=-100;
    bool draftDirty=false;
    string draftPacket;
    array<double> draftTransform, draftSize;
}
array<Participant@> players;
int Index(const string &in id) { for(uint i=0;i<players.length();i++) if(players[i].id==id) return int(i);return -1; }
Participant@ Me() {int i=Index(Together::OwnId());return i<0?null:players[i];}
bool All(int flag) {
    if(players.length()==0 || players.length()>4) return false;
    for(uint i=0;i<players.length();i++) {
        Participant@ p=players[i];
        if(p.departed) continue;
        if(flag==0 && !p.placed) return false;
        if(flag==1 && (!p.ready || p.readyHash!=mapHash)) return false;
        if(flag==2 && !p.terminal) return false;
        if(flag==3 && !p.replayReady) return false;
        if(flag==4 && !p.done) return false;
        if(flag==5 && !p.skip) return false;
        if(flag==6 && !p.resultsReceived) return false;
    }
    return true;
}
string Roster() {string value="";for(uint i=0;i<players.length();i++) value+=(i==0?"":",")+players[i].id;return value;}
void SyncParticipants() {
    array<string>@ ids=Together::LobbyMemberIds();array<string>@ names=Together::LobbyMembers();
    array<string> sorted=ids;sorted.sortAsc();
    string host=Together::LobbyOwnerId();int at=sorted.find(host);
    if(at>=0) {sorted.removeAt(at);sorted.insertAt(0,host);}
    string expected="";for(uint i=0;i<sorted.length();i++) expected+=(i==0?"":",")+sorted[i];
    if(sessionActive) {
        if (host!=ownerId) {
            if (leftSince<0) leftSince=Host::Time();
            if (Host::Time()-leftSince>2) StopParty("The host disconnected.");
            return;
        }
        leftSince=-1;
        for (uint i=0;i<players.length();i++) {
            Participant@ p=players[i];
            if (p.departed || ids.find(p.id)>=0) continue;
            p.departed=true;
            ClearBuildPreview(i);
            for (int j=int(links.length())-1;j>=0;j--)
                if (links[j].id==p.id) links.removeAt(j);
            Notice(p.name+" left. The remaining players can continue.");
        }
        return;
    }
    if(expected==Roster()) return;
    players.resize(0);
    for(uint i=0;i<sorted.length();i++) {
        Participant@ p=Participant();p.id=sorted[i];int j=ids.find(p.id);p.name=j>=0 && uint(j)<names.length()?names[j]:"Player";players.insertLast(p);
    }
    array<PartyLink@> current;
    for(uint i=0;i<players.length();i++) if(players[i].id!=Together::OwnId()) {
        PartyLink@ link=Link(players[i].id);if(link is null) {@link=PartyLink();link.id=players[i].id;}
        current.insertLast(link);
    }
    links=current;
}
bool Compatible() {
    if(players.length()<2 || players.length()>4) return false;
    for(uint i=0;i<links.length();i++) if(links[i].version!=VERSION || Host::Time()-links[i].seen>15) return false;
    return links.length()+1==players.length();
}
const double REPLAY_LOAD_LIMIT=20;
const double REPLAY_TRANSFER_IDLE_LIMIT=75, REPLAY_TRANSFER_TOTAL_LIMIT=600;
bool raceLoaded=false, raceReloading=false, goQueued=false, replayPlanned=false;
bool replayFailed=false, forceResults=false;
bool watchQueued=false, fallbackPlayback=false;
bool raceSkipCommitted=false;
bool buildCommitted=false, raceSawGo=false, replayCut=false;
string committedBuild;
double raceStartedAt=0, resultHoldAt=0;
double raceTransferProgress=0;
double replayLastClock=0, replayLastProgress=0;
double replayStartedAt=0;
int startedRun=-1;
void GroupNewRound() {
    raceLoaded=false;
    raceReloading=false;
    goQueued=false;
    replayPlanned=false;
    replayFailed=false;
    forceResults=false;
    watchQueued=false;
    fallbackPlayback=false;
    raceSkipCommitted=false;
    buildCommitted=false;
    committedBuild="";
    raceSawGo=false;
    replayCut=false;
    for (uint i=0;i<observedReplayChunks.length();i++) observedReplayChunks[i]=0;
    resultHoldAt=-1;
    ResetDraftBroadcast();
    safeTransform.resize(0);
    ResetRaceClock();
    startedRun=-1;
    for (uint i=0; i<players.length(); i++) {
        Participant@ p=players[i];
        p.piece=""; p.replay=""; p.readyHash=""; p.pendingFinish="";
        p.placed=false; p.previewed=false; p.ready=false; p.terminal=false; p.unverified=false;
        p.resultsReceived=false;
        p.replayReady=false; p.done=false; p.skip=false;
        p.raceSkipVote=false; p.skippedRace=false;
        p.finish=-1; p.ghost=-1; p.replayBall=0; p.replayDuration=0;
        p.draftSequence=0;
    }
}

int RaceSkipVotes(int &out eligible) {
    eligible=0;
    int votes=0;
    for (uint i=0; i<players.length(); i++) {
        Participant@ p=players[i];
        if (p.departed || p.terminal) continue;
        eligible++;
        if (p.raceSkipVote) votes++;
    }
    return votes;
}

bool CanVoteSkipRace() {
    if (phase!=RACING || raceSkipCommitted) return false;
    Participant@ mine=Me();
    return mine !is null && !mine.terminal;
}

void GroupSubmit(bool timedOut=false) {
    if (phase!=BUILD || ownPlaced || Me() is null) return;
    int index=offers[selected<0?0:selected];
    array<double> transform;
    string item;
    if (selected>=0 && ReadOfferTransform(transform)) item=EncodePlacement(index,transform);
    if (timedOut && item=="") {
        item=EncodePlacement(index,safeTransform);
        if (item=="") item=EncodePlacement(index,InitialOfferTransform(index));
    }
    if (item=="" && !timedOut) {
        Notice("Place the object away from the start and finish.");
        return;
    }
    if (item=="") {
        item="-";
        Notice("No valid placement. Your object was skipped.");
    }
    Participant@ p=Me();
    p.piece=item; p.placed=true; p.previewed=true; ownPlaced=true;
    if (!SendBlob("P",item)) { Abort("Could not send the placement."); return; }
    lastUi=-100;
    Log::Info("PARTY committed participant="+p.id+" round="+roundNumber+(timedOut?" timeout":" manual"));
}

void RememberDraft() {
    array<double> transform;
    if (ownPlaced || selected<0 || !ReadOfferTransform(transform)) return;
    if (ValidTransform(offers[selected],transform)) safeTransform=transform;
}

void ShowLockedPlacements() {
    // Native paste clears selection. Let an in-flight gizmo drag finish before it runs.
    if (Input::Down(Input::MouseLeft)) return;
    for (uint i=0; i<players.length(); i++) {
        Participant@ p=players[i];
        if (p.departed || !p.placed || p.previewed) continue;
        p.previewed=true;
        int index;
        array<double> transform;
        if (!DecodePlacement(p.piece,index,transform)) continue;
        array<int>@ current=Editor::Selection();
        bool draftSelected=!ownPlaced && pieceId>=0 && current.find(pieceId)>=0;
        // Paste inside the editor's placement bounds, then move the preview to the
        // confirmed location. A direct paste far from the editor can be unregistered.
        array<double> spawn=InitialOfferTransform(index);
        for (uint j=3; j<9; j++) spawn[j]=transform[j];
        int preview=SpawnOffer(index,spawn,int(i));
        if (preview<0 || !Editor::SetLocation(preview,transform[0],transform[1],transform[2])) {
            Log::Warn("PARTY locked object preview could not spawn");
            continue;
        }
        if (draftSelected) {
            array<int> draft={pieceId};
            Editor::Select(draft);
        }
        Log::Info("PARTY locked object shown round="+roundNumber+" participant="+p.id);
        return;
    }
}

void GroupBlob(const string &in from,const string &in kind,const string &in payload) {
    if (phase==STOPPED) return;
    int at=Index(from);
    if (at<0 || !sessionActive) { Abort("Unknown party participant."); return; }
    Participant@ p=players[at];
    if (kind=="P") {
        if (buildCommitted && phase!=BUILD && phase!=BUILD_LOADING) return;
        int item;
        array<double> transform;
        if ((phase!=BUILD && phase!=BUILD_LOADING) || p.placed || (payload!="-" && !DecodePlacement(payload,item,transform))) {
            Abort("Invalid, duplicate or late object.");
            return;
        }
        p.piece=payload; p.placed=true;
        ClearBuildPreview(at);
        return;
    }
    if (kind=="R") {
        if (phase==RACE_LOADING && !Hosting() && Me().ready && p.ready) {
            p.pendingFinish=payload;
            return;
        }
        if (phase!=RACING || !raceSawGo || p.terminal) return;
        AcceptFinishPayload(p,payload);
        return;
    }
    Abort("Unexpected party data.");
}

void AcceptFinishPayload(Participant@ p, const string &in payload) {
    if (payload=="DNF" || payload=="VOTE") {
        p.terminal=true;
        p.skippedRace=payload=="VOTE";
        return;
    }
    int line=payload.findFirst("\n");
    uint read=0;
    double finish=line<0?-1:parseFloat(payload.substr(0,line),read);
    string replay=line<0?"":payload.substr(line+1);
    AcceptFinish(p,read==uint(line)?finish:-1,replay);
}

void AcceptFinish(Participant@ p, double finish, const string &in recording) {
    p.terminal=true;
    p.unverified=!ValidFinishRecording(finish,recording);
    if (!p.unverified) {
        p.finish=finish;
        p.replay=recording;
    }
}

void StartLocalRace() {
    Camera::Release();
    Race::HideBall(false);
    UI::SetCursorVisible(false);
    Hud::HideGame(false);
    if (!raceLoaded || !Race::StartLocal()) { Abort("The local race could not start."); return; }
    raceStartedAt=Host::Time();
    raceTransferProgress=raceStartedAt;
    raceSawGo=true;
    Phase(RACING);
    for (uint i=0;i<players.length();i++) {
        Participant@ p=players[i];
        if (p.pendingFinish=="") continue;
        AcceptFinishPayload(p,p.pendingFinish);
        p.pendingFinish="";
    }
    window.visible=false;
    confirmEnd.visible=false;
}

void GroupControl(const string &in from,array<string>@ p) {
    if(p.length()==0 || phase==STOPPED) return;
    if(p[0]=="START") {
        if(from!=Together::LobbyOwnerId() || Hosting() || sessionActive || !Compatible() || p.length()!=6 || p[3]!=Roster() || p[4].length()>3 || p[4].findFirstNotOf("0123456789")>=0 || parseInt(p[4])<1 || parseInt(p[4])>100 || p[2].length()>3 || p[2].findFirstNotOf("0123456789")>=0 || parseInt(p[2])<1 || parseInt(p[2])>600 || p[5].length()>3 || p[5].findFirstNotOf("0123456789")>=0 || parseInt(p[5])<MIN_BUILD_SECONDS || parseInt(p[5])>600) {Abort("Invalid party start or roster.");return;}
        if (p[1].length()!=24 || p[1].findFirstNotOf("0123456789abcdefABCDEF")>=0) { Abort("Invalid party identity."); return; }
        raceSeconds=parseInt(p[2]);roundLimit=parseInt(p[4]);buildSeconds=parseInt(p[5]);Begin(p[1]);return;
    }
    int at=Index(from);
    if (at<0 || !sessionActive || p.length()<3 || p[1]!=session) {
        Abort("Party message belongs to another round.");
        return;
    }
    int incomingRound=parseInt(p[2]);
    if (incomingRound<roundNumber) return;
    if (incomingRound!=roundNumber) { Abort("Party message belongs to another round."); return; }
    Participant@ sender=players[at];
    bool fromHost=from==ownerId && !Hosting();
    if (p[0]=="BUILD_MAP" && fromHost && p.length()==players.length()+3 &&
        (phase==BUILD_LOADING || phase==BUILD) && !buildCommitted) {
        array<string> placements;
        for (uint i=3;i<p.length();i++) placements.insertLast(p[i]);
        committedBuild=join(placements,"|");
        buildCommitted=true;
        return;
    }
    if (p[0]=="READY" && p.length()==4 && (phase==BUILD_LOADING || phase==BUILD || phase==RACE_LOADING || phase==RACING)) {
        sender.ready=true; sender.readyHash=p[3];
        if (mapHash!="" && sender.readyHash!=mapHash) Abort("A participant loaded a different track.");
        return;
    }
    if (p[0]=="GO" && p.length()==3 && fromHost && phase==RACE_LOADING && Me().ready) {
        goQueued=true;
        return;
    }
    if (p[0]=="RACE_SKIP_VOTE" && p.length()==3) {
        if ((phase==RACE_LOADING || phase==RACING) && !sender.terminal) sender.raceSkipVote=true;
        return;
    }
    if (p[0]=="RACE_SKIP" && p.length()==3 && fromHost) {
        if (phase==RACE_LOADING || phase==RACING) raceSkipCommitted=true;
        return;
    }
    if (p[0]=="DNF" && (p.length()==3 || (p.length()==4 && p[3]=="vote")) &&
        !sender.terminal) {
        string value=p.length()==4?"VOTE":"DNF";
        if (phase==RACING) AcceptFinishPayload(sender,value);
        else if (phase==RACE_LOADING && !Hosting() && Me().ready && sender.ready) sender.pendingFinish=value;
        return;
    }
    if (p[0]=="UNVERIFIED" && p.length()==3 && !sender.terminal) {
        if (phase==RACING) AcceptFinish(sender,-1,"");
        else if (phase==RACE_LOADING && !Hosting() && Me().ready && sender.ready) sender.pendingFinish="UNVERIFIED";
        return;
    }
    if (p[0]=="RECEIVED" && p.length()==3 && (phase==RACING || phase==REPLAY_LOADING || phase==WATCHING)) {
        sender.resultsReceived=true;
        return;
    }
    if (p[0]=="REPLAY_READY" && p.length()==3) {
        if (phase==RACING || phase==REPLAY_LOADING) sender.replayReady=true;
        return;
    }
    if (p[0]=="REPLAY_FAILED" && p.length()==3 &&
        (phase==RACING || phase==REPLAY_LOADING || phase==WATCHING)) {
        if (Hosting() && (phase!=WATCHING || (replayPlanned && resultHoldAt<0))) replayFailed=true;
        return;
    }
    if (p[0]=="WATCH" && p.length()==3 && fromHost) {
        if (phase==RACING || phase==REPLAY_LOADING) watchQueued=true;
        return;
    }
    if (p[0]=="WATCH_LOCAL" && p.length()==3 && fromHost) {
        if (phase==RACING || phase==REPLAY_LOADING || (phase==WATCHING && replayPlanned && resultHoldAt<0)) {
            fallbackPlayback=true;
            replayFailed=false;
            watchQueued=true;
        }
        return;
    }
    if (p[0]=="RESULTS" && p.length()==3 && fromHost &&
        (phase==RACING || phase==REPLAY_LOADING || phase==WATCHING)) {
        forceResults=true;
        return;
    }
    if (p[0]=="DONE" && p.length()==3 && (phase==RACING || phase==REPLAY_LOADING || phase==WATCHING)) { sender.done=true; return; }
    if (p[0]=="SKIP" && p.length()==3 && (phase==REPLAY_LOADING || phase==WATCHING)) { sender.skip=true; return; }
    if (p[0]=="NEXT" && p.length()==4 && fromHost && phase==WATCHING && parseInt(p[3])==roundNumber+1) {
        nextRoundQueued=true;
        return;
    }
    Log::Warn("PARTY ignored control " + p[0] + " in phase " + phase + " round=" + roundNumber);
}

void AdvanceParty() {
    RemoveReplayBalls();
    if (roundNumber>=roundLimit) {
        Phase(PARTY_DONE);
        window.visible=true;
        Log::Info("PARTY configured rounds complete="+roundLimit);
    } else NewRound(roundNumber+1);
}

void HostAdvanceParty() {
    if (!Hosting() || phase!=WATCHING || !Me().done || !All(4)) return;
    Enqueue("NEXT|"+session+"|"+roundNumber+"|"+(roundNumber+1));
    AdvanceParty();
}

void UpdateLocalResult(double now) {
    Participant@ p=Me();
    if (p.terminal) return;
    if (Race::IsActive() && Race::RunId()>=0 && startedRun<0) {
        if (!Race::ContinuousRespawn(true)) {
            Abort("Continuous respawn could not initialize on this track.");
            return;
        }
        startedRun=Race::RunId();
        StartPartyRecording(now,p.name);
        Log::Info("PARTY race cursor="+(UI::CursorShown()?"shown":"hidden")+" round="+roundNumber);
    }
    if (Race::IsActive() && Race::RunId()>=0 && Race::RunId()!=startedRun) {
        // Keep the party deadline and its recording across a native restart.
        startedRun=Race::RunId();
        Race::ContinuousRespawn(true);
        Log::Info("PARTY native restart kept the round clock");
    }
    if (startedRun<0) {
        if (now-raceStartedAt>12) Abort("The local race did not start.");
        return;
    }
    double elapsed=PartyRaceElapsed();
    if (Race::IsComplete() && elapsed<=raceSeconds) {
        string recording=FinishPartyRecording(elapsed);
        if (recording=="") Log::Warn("PARTY finished without a transferable replay");
        if (ValidFinishRecording(elapsed,recording) &&
            SendBlob("R",formatFloat(elapsed,"",0,6)+"\n"+recording)) {
            AcceptFinish(p,elapsed,recording);
        } else {
            AcceptFinish(p,-1,"");
            Enqueue("UNVERIFIED|"+session+"|"+roundNumber);
        }
    } else if (raceSkipCommitted || elapsed>=raceSeconds) {
        p.terminal=true;
        p.skippedRace=raceSkipCommitted && elapsed<raceSeconds;
        Enqueue("DNF|"+session+"|"+roundNumber+(p.skippedRace?"|vote":""));
    } else if (Race::IsActive()) SamplePartyRecording(elapsed);
    if (p.terminal) {
        ResetRaceClock();
        Hud::HideGame(true);
        window.visible=true;
        lastUi=-100;
    }
}

void ReportReplayFailure(const string &in reason) {
    if (replayFailed) return;
    replayFailed=true;
    Log::Warn("PARTY replay unavailable: "+reason);
    if (!Hosting()) Enqueue("REPLAY_FAILED|"+session+"|"+roundNumber);
}

void ShowResultsOnly() {
    if (replayPlanned || phase!=WATCHING) {
        Replay::StopGhosts();
        RemoveReplayBalls();
        replayPlanned=false;
        watchQueued=false;
        ShowCourseOverview();
        if (phase!=WATCHING) Phase(WATCHING);
        if (resultHoldAt<0) resultHoldAt=Host::Time();
        Log::Info("PARTY showing results without replay");
    }
    forceResults=false;
    replayFailed=false;
}

void HostShowResults() {
    if (!Hosting() || !All(2) || (phase!=REPLAY_LOADING && phase!=WATCHING)) return;
    if (phase==WATCHING && !replayPlanned) return;
    Enqueue("RESULTS|"+session+"|"+roundNumber);
    ShowResultsOnly();
}

void PrepareResults() {
    if (raceSkipCommitted && Race::IsPaused()) Race::SetPaused(false);
    array<string> names, recordings;
    bool completeRecordings=true;
    for (uint i=0; i<players.length(); i++) {
        Participant@ p=players[i];
        if (p.departed || p.finish<=0) continue;
        if (p.replay=="") {completeRecordings=false;continue;}
        p.ghost=int(names.length());
        names.insertLast(p.name);
        recordings.insertLast(p.replay);
    }
    replayPlanned=names.length()>0;
    Me().resultsReceived=true;
    Enqueue("RECEIVED|"+session+"|"+roundNumber);
    fallbackPlayback=fallbackPlayback || names.length()==1 || !completeRecordings;
    if (!replayPlanned) { ShowResultsOnly(); return; }
    Phase(REPLAY_LOADING);
    if (forceResults) { ShowResultsOnly(); return; }
    if (Hosting() && replayFailed) { HostShowResults(); return; }
    if (!fallbackPlayback && !Replay::PrepareGhosts(names,recordings)) {
        ReportReplayFailure("could not load: "+Replay::GhostError());
    }
    Log::Info("PARTY finished players="+names.length());
}

void RemoveReplayBalls() {
    for (uint i=0;i<players.length();i++) {
        if (players[i].replayBall!=0) Draw::Remove(players[i].replayBall);
        players[i].replayBall=0;
    }
}

void HostFallbackPlayback() {
    if (phase==WATCHING) { HostShowResults(); return; }
    Enqueue("WATCH_LOCAL|"+session+"|"+roundNumber);
    fallbackPlayback=true;
    replayFailed=false;
    StartPlayback();
}

void StartPlayback() {
    watchQueued=false;
    int count=0;
    if (fallbackPlayback) {
        Replay::StopGhosts();
        RemoveReplayBalls();
        for (uint i=0;i<players.length();i++) {
            Participant@ p=players[i];
            if (p.departed || p.ghost<0) continue;
            p.replayBall=Ghosts::ReplayBall(p.replay);
            if (p.replayBall==0) {p.ghost=-1;continue;}
            p.replayDuration=Ghosts::ReplayTime(p.replayBall);
            Ghosts::PlaceReplayBall(p.replayBall,0);
            count++;
        }
        if (count==0) { ShowResultsOnly(); return; }
    } else if (!Replay::StartGhosts()) {
        ReportReplayFailure("could not start: "+Replay::GhostError());
        return;
    } else count=Replay::GhostCount();
    ShowCourseOverview();
    if (phase!=WATCHING) Phase(WATCHING);
    replayStartedAt=Host::Time();
    resultHoldAt=-1;
    replayLastClock=0;
    replayLastProgress=Host::Time();
    Log::Info("PARTY ghosts="+count+(fallbackPlayback?" local":" native"));
}

void ShowResults(double now) {
    double clock=fallbackPlayback?Max(0,now-replayStartedAt):Replay::GhostTime();
    if (replayPlanned && fallbackPlayback && resultHoldAt<0) {
        for (uint i=0;i<players.length();i++) {
            Participant@ p=players[i];
            if (p.replayBall!=0) Ghosts::PlaceReplayBall(p.replayBall,clock<p.replayDuration?clock:p.replayDuration);
        }
    }
    if (clock>replayLastClock) { replayLastClock=clock; replayLastProgress=now; }
    if (replayPlanned && resultHoldAt<0 && now-replayLastProgress>5) {
        ReportReplayFailure("playback stopped advancing");
        return;
    }
    bool allShown=true;
    bool revealAll=!replayPlanned || All(5) || resultHoldAt>=0;
    string shown="";
    for (uint i=0; i<players.length(); i++) {
        Participant@ p=players[i];
        if (p.departed) { shown+=p.name+" - Left party\n"; continue; }
        if (p.unverified) { shown+=p.name+" - Finish unverified\n"; continue; }
        if (p.finish<=0) { shown+=p.name+(p.skippedRace?" - DNF (race skipped)\n":" - DNF (time limit)\n"); continue; }
        if (!revealAll && p.ghost>=0 && clock+0.001<(fallbackPlayback?p.replayDuration:Replay::GhostDuration(p.ghost))) { allShown=false; continue; }
        int rank=1;
        bool tie=false;
        for (uint j=0; j<players.length(); j++) {
            if (i==j || players[j].departed || players[j].finish<=0) continue;
            double other=players[j].finish;
            if (other<p.finish-0.0005) rank++;
            else if (Math::abs(other-p.finish)<0.0005) tie=true;
        }
        string place=rank==1?"1st":rank==2?"2nd":rank==3?"3rd":"4th";
        shown+=p.name+" - "+place+"  "+formatFloat(p.finish,"",0,3)+" s"+(tie?" (tie)":"")+"\n";
    }
    result.text=shown;
    if (resultHoldAt<0 && allShown) {
        resultHoldAt=now;
        Log::Info("PARTY results hold started");
    }
    if (resultHoldAt>=0 && !Me().done && now-resultHoldAt>=RESULTS_HOLD_SECONDS) {
        Me().done=true;
        Enqueue("DONE|"+session+"|"+roundNumber);
    }
    if (Hosting() && All(4) && TransportIdle()) HostAdvanceParty();
    else if (!Hosting() && Me().done && nextRoundQueued) AdvanceParty();
    else if (All(6) && resultHoldAt>=0 && now-resultHoldAt>120) Abort("A participant did not finish showing results.");
}

void ApplyReplayCut(const string &in value) {
    if (replayCut || (phase!=RACING && phase!=REPLAY_LOADING && phase!=WATCHING)) return;
    array<string>@ fields=value.split("|");
    if (fields.length()!=players.length()+2 || fields[0]!=session || fields[1]!=""+roundNumber) return;
    replayCut=true;
    AdvanceTransferEpoch();
    for (uint i=0;i<players.length();i++) {
        Participant@ p=players[i];
        string entry=fields[i+2];
        p.terminal=true; p.done=false;
        p.skippedRace=entry=="V";
        p.unverified=entry=="U";
        p.finish=entry=="D" || p.skippedRace || p.unverified?-1:parseFloat(entry);
    }
    ResetRaceClock();
    ShowResultsOnly();
    resultHoldAt=Host::Time();
    Notice("Replay transfer timed out. Showing available results.");
}

void CheckReplayTransfer(double now) {
    if (replayCut) return;
    if (!Hosting()) {
        ApplyReplayCut(Together::LobbyData("party_replay_cut"));
        return;
    }
    if ((phase!=RACING && phase!=REPLAY_LOADING && phase!=WATCHING) || All(6)) return;
    double expected=raceStartedAt+raceSeconds+12;
    if (now<expected+REPLAY_TRANSFER_TOTAL_LIMIT &&
        now<Max(expected,raceTransferProgress)+REPLAY_TRANSFER_IDLE_LIMIT) return;
    string value=session+"|"+roundNumber;
    for (uint i=0;i<players.length();i++) {
        Participant@ p=players[i];
        value+="|"+(p.finish>0?formatFloat(p.finish,"",0,6):
            !p.terminal || p.unverified?"U":p.skippedRace?"V":"D");
    }
    if (Together::SetLobbyData("party_replay_cut",value)) ApplyReplayCut(value);
}

void OpenCommittedRace() {
    array<string>@ placements=committedBuild.split("|");
    array<string> items;
    for (uint i=0;i<placements.length();i++) {
        if (placements[i]=="-") continue;
        string item=MapItem(join(placements[i].split(","),"|"),int(i));
        if (item=="") { Abort("Could not assemble the round map."); return; }
        items.insertLast(item);
    }
    for (uint i=0;i<items.length();i++) additions.insertLast(items[i]);
    if (!OpenRoundRace()) { Abort("The round map could not open."); return; }
    Log::Info("PARTY map="+mapHash+" items="+(basePieceCount+int(additions.length())));
}

void GroupRound() {
    double now=Host::Time();
    if (phase==BUILD_LOADING) {
        if (BuildMapLoaded()) {
            raceFile=RemoveMap(raceFile);
            // OpenMap has already copied the map into the editor. Its original
            // staging file can be removed before the editor accepts manual saves.
            buildFile=RemoveMap(buildFile);
            Hud::HideEditor(true);
            SelectOffers();
            buildDeadline=now+buildSeconds;
            Phase(BUILD);
            Log::Info("PARTY build seconds="+buildSeconds+" round="+roundNumber);
        } else if (now-phaseSince>60) Abort("The build phase did not load.");
    }
    if (phase==BUILD) {
        // Freecam can present as an editor test run. The same build level and draft
        // survive the camera toggle, so only pause editor work until control returns.
        bool editorActive=Editor::IsOpen() && !Editor::IsTesting();
        if (editorActive) {
            RememberDraft();
            if (!All(0) || !TransportIdle()) ShowLockedPlacements();
        }
        UpdateBuildPreviews(now,editorActive);
        if (!ownPlaced && now>=buildDeadline) {
            // Read the live transform after the release frame if the timer hits mid-drag.
            // A held button cannot keep the rest of the party waiting indefinitely.
            bool dragging=editorActive && selected>=0 && Input::Down(Input::MouseLeft) &&
                Editor::Selection().find(pieceId)>=0;
            if (!dragging || now>=buildDeadline+0.65) GroupSubmit(true);
        }
        if (editorActive) RestrictBuildSelection();
        if (Hosting() && !buildCommitted && All(0) && TransportIdle()) {
            array<string> placements;
            for (uint i=0; i<players.length(); i++) {
                Participant@ p=players[i];
                placements.insertLast(p.placed?join(p.piece.split("|"),","):"-");
            }
            committedBuild=join(placements,"|");
            Enqueue("BUILD_MAP|"+session+"|"+roundNumber+"|"+committedBuild);
            buildCommitted=true;
        }
        if (phase==BUILD && buildCommitted) OpenCommittedRace();
        else if (phase==BUILD && now-phaseSince>buildSeconds+90) Abort("Not all participants placed an object.");
    }
    if (phase==RACE_LOADING) {
        bool localRace=Race::OnTrack() && !Editor::IsOpen() && Race::TrackKey()==expectedRaceKey;
        if (localRace && (Race::IsActive() || Race::IsComplete()) && !raceReloading) {
            Camera::Release();
            Race::HideBall(false);
            if (!Tracks::OpenLocal(raceFile)) { Abort("Could not reload the round after a native start."); return; }
            raceLoaded=false;
            raceReloading=true;
            Phase(RACE_LOADING);
            Notice("Returning to Ready. Start the round from the Party Mode panel.");
            Log::Info("PARTY recovering from a native start before Ready");
            return;
        }
        if (!raceLoaded && localRace && !Race::IsActive() && !Race::IsComplete()) {
            raceLoaded=true;
            raceReloading=false;
            ShowCourseOverview();
            buildFile=RemoveMap(buildFile);
            lastUi=-100;
            for (uint i=0; i<players.length(); i++) {
                if (players[i].ready && players[i].readyHash!=mapHash) {
                    Abort("A participant loaded a different track.");
                    return;
                }
            }
        }
        if (raceLoaded && Hosting() && All(1) && TransportIdle()) {
            Enqueue("GO|"+session+"|"+roundNumber);
            StartLocalRace();
        } else if (raceLoaded && goQueued) {
            StartLocalRace();
        } else if (!raceLoaded && now-phaseSince>90) Abort("The local race did not load.");
    }
    if (phase==RACING) {
        UpdateLocalResult(now);
        if (phase!=RACING) return;
        if (Hosting() && !raceSkipCommitted) {
            int eligible;
            int votes=RaceSkipVotes(eligible);
            if (eligible>0 && votes==eligible) {
                raceSkipCommitted=true;
                Enqueue("RACE_SKIP|"+session+"|"+roundNumber);
                Log::Info("PARTY voted to skip race round="+roundNumber);
            }
        }
        if (All(2)) PrepareResults();
    }
    if (phase==REPLAY_LOADING) {
        if (forceResults) ShowResultsOnly();
        else if (watchQueued && (fallbackPlayback || (!replayFailed && Replay::GhostsReady()))) StartPlayback();
        else if (Hosting() && (replayFailed || (All(6) && now-phaseSince>REPLAY_LOAD_LIMIT))) HostFallbackPlayback();
        else if (!Me().replayReady && !replayFailed && (fallbackPlayback || Replay::GhostsReady())) {
            Me().replayReady=true;
            Enqueue("REPLAY_READY|"+session+"|"+roundNumber);
        }
        if (phase==REPLAY_LOADING && Hosting() && !replayFailed && All(3) && TransportIdle()) {
            Enqueue("WATCH|"+session+"|"+roundNumber);
            StartPlayback();
        } else if (phase==REPLAY_LOADING && All(6) && now-phaseSince>120) Abort("The host did not start the replay or results.");
    }
    if (phase==WATCHING) {
        if (forceResults) ShowResultsOnly();
        else if (watchQueued && fallbackPlayback && replayPlanned && resultHoldAt<0) StartPlayback();
        else if (Hosting() && replayFailed && replayPlanned && resultHoldAt<0) HostFallbackPlayback();
        ShowResults(now);
    }
}
void GroupUpdate() {
    if(create.Clicked()) {noticeUntil=0;ResetTransport();players.resize(0);Together::CreateLobby(Together::Friends,4);}
    if(invite.Clicked() && !Together::InviteDialog()) Notice("Steam invite unavailable. Share the invite code.");
    if(copyCode.Clicked()) Host::SetClipboard("BPM1:"+Together::LobbyId());
    if(joinButton.Clicked() || code.Submitted()) JoinCode();
    string invitation=Together::TakeInvite();if(invitation!="" && !sessionActive) Together::JoinLobby(invitation);
    string current=Together::LobbyState()=="in lobby"?Together::LobbyId():"";
    if(current!=lobbyId) {
        if(sessionActive) {Abort("The party lobby closed.");return;}
        lobbyId=current;ResetTransport();players.resize(0);lastHello=-100;
        if(current!="" && Hosting()) {Together::SetLobbyData("ballest_party",VERSION);Together::SetLobbyData("party_race_seconds",""+raceSeconds);Together::SetLobbyData("party_rounds",""+roundLimit);Together::SetLobbyData("party_build_seconds",""+buildSeconds);}
    }
    if (sessionActive && !Hosting() && Together::LobbyData("party_ended")==session) {
        StopParty("The host ended the party.");
        return;
    }
    SyncParticipants();if(phase==STOPPED) return;
    if (sessionActive) CheckReplayTransfer(Host::Time());
    if(current!="" && !Hosting() && !sessionActive) {
        string count=Together::LobbyData("party_rounds");
        if(count.length()>0 && count.length()<=3 && count.findFirstNotOf("0123456789")<0 && parseInt(count)>=1 && parseInt(count)<=100) roundLimit=parseInt(count);
        string shared=Together::LobbyData("party_race_seconds");if(shared.length()>0 && shared.length()<=3 && shared.findFirstNotOf("0123456789")<0 && parseInt(shared)>=1 && parseInt(shared)<=600) raceSeconds=parseInt(shared);
        string build=Together::LobbyData("party_build_seconds");if(build.length()>0 && build.length()<=3 && build.findFirstNotOf("0123456789")<0 && parseInt(build)>=MIN_BUILD_SECONDS && parseInt(build)<=600) buildSeconds=parseInt(build);
    }
    if(current!="" && !sessionActive && Host::Time()-lastHello>3) {Together::SendPluginMessage("H7|"+VERSION);lastHello=Host::Time();}
    ReceiveTransport();
    if(start.Clicked()) {
        if(!Hosting() || !Compatible()) Notice("A party needs 2–4 players with the same plugin version.");
        else {noticeUntil=0;string token=Data::Digest(Together::LobbyId()+"|"+Host::Time()).substr(0,24);Enqueue("START|"+token+"|"+raceSeconds+"|"+Roster()+"|"+roundLimit+"|"+buildSeconds);Begin(token);}
    }
    if (nextRound.Clicked()) HostAdvanceParty();
    if (showResultsButton.Clicked()) HostShowResults();
    if(phase==BUILD && !ownPlaced && Editor::IsOpen() && !Editor::IsTesting() && !confirmEnd.visible) {
        for(uint i=0;i<3;i++) {
            if(choicePreviews[i].Clicked() && selected<0) {
                if(ChooseOffer(int(i))) {picker.visible=false; lastUi=-100;}
                else Notice("Could not place that object.");
            }
        }
        if (resetScale.Clicked() && !ResetOfferScale()) Notice("Could not reset the selected object.");
        if(commit.Clicked()) GroupSubmit();
    }
    if (readyButton.Clicked() && phase==RACE_LOADING && raceLoaded && !Me().ready) {
        Me().ready=true;
        Me().readyHash=mapHash;
        Enqueue("READY|"+session+"|"+roundNumber+"|"+mapHash);
    }
    if(sessionActive && phase!=STOPPED) GroupRound();
    PumpTransport(); BroadcastDraft(Host::Time());
    if(Host::Time()-lastUi>0.2) {lastUi=Host::Time();Refresh();}
}
