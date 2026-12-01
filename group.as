class Participant {
    string id,name,piece,replay,readyHash;
    bool placed=false,ready=false,terminal=false,replayReady=false,done=false,skip=false;
    double finish=-1;
    int ghost=-1;
}
array<Participant@> players;
int Index(const string &in id) { for(uint i=0;i<players.length();i++) if(players[i].id==id) return int(i);return -1; }
Participant@ Me() {int i=Index(Together::OwnId());return i<0?null:players[i];}
bool All(int flag) {
    if(players.length()<2 || players.length()>4) return false;
    for(uint i=0;i<players.length();i++) {
        Participant@ p=players[i];
        if(flag==0 && !p.placed) return false;
        if(flag==1 && (!p.ready || p.readyHash!=mapHash)) return false;
        if(flag==2 && !p.terminal) return false;
        if(flag==3 && !p.replayReady) return false;
        if(flag==4 && !p.done) return false;
        if(flag==5 && !p.skip) return false;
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
        if(expected!=Roster() || host!=ownerId) {if(leftSince<0) leftSince=Host::Time();if(Host::Time()-leftSince>2) Abort("A participant left or the host changed. Start a new party.");}
        else leftSince=-1;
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
bool raceLoaded=false, raceReloading=false, goQueued=false, replayPlanned=false;
bool replayFailed=false, forceResults=false, recoveringBuild=false;
double raceStartedAt=0, resultHoldAt=0, buildRecoveryAt=-1, lastDraftRead=0;
double replayLastClock=0, replayLastProgress=0;
int startedRun=-1;
void GroupNewRound() {
    raceLoaded=false;
    raceReloading=false;
    goQueued=false;
    replayPlanned=false;
    replayFailed=false;
    forceResults=false;
    recoveringBuild=false;
    buildRecoveryAt=-1;
    draftTransform.resize(0);
    ClearRunSamples();
    startedRun=-1;
    for (uint i=0; i<players.length(); i++) {
        Participant@ p=players[i];
        p.piece=""; p.replay=""; p.readyHash="";
        p.placed=false; p.ready=false; p.terminal=false;
        p.replayReady=false; p.done=false; p.skip=false;
        p.finish=-1; p.ghost=-1;
    }
}

void GroupSubmit() {
    if (phase!=BUILD || ownPlaced || Me() is null) return;
    if (selected<0 && !ChooseOffer(0)) { Notice("The object could not be placed."); return; }
    string item=CaptureOffer();
    if (item=="") {
        Notice("Keep your selected object in the editor and move it away from the finish area.");
        return;
    }
    Participant@ p=Me();
    p.piece=item; p.placed=true; ownPlaced=true;
    SendBlob("P",item);
    Log::Info("PARTY committed participant="+p.id+" round="+roundNumber);
}

void GroupBlob(const string &in from,const string &in kind,const string &in payload) {
    if (phase==STOPPED) return;
    int at=Index(from);
    if (at<0 || !sessionActive) { Abort("Unknown party participant."); return; }
    Participant@ p=players[at];
    if (kind=="P") {
        int item;
        array<double> transform;
        if ((phase!=BUILD && phase!=BUILD_LOADING) || p.placed || !DecodePlacement(payload,item,transform)) {
            Abort("Invalid, duplicate or late object.");
            return;
        }
        p.piece=payload; p.placed=true;
        return;
    }
    if (kind=="R" && (phase==RACE_LOADING || phase==RACING) && !p.terminal) {
        int line=payload.findFirst("\n");
        uint read=0;
        double finish=line<0?-1:parseFloat(payload.substr(0,line),read);
        if (!(finish>0 && finish<=raceSeconds+0.001) || read!=uint(line)) {
            Abort("Invalid finish time.");
            return;
        }
        p.replay=payload.substr(line+1);
        if (p.replay=="") { Abort("A finisher did not send a recording."); return; }
        p.finish=finish; p.terminal=true;
        return;
    }
    Abort("Unexpected party data.");
}

void StartLocalRace() {
    if (!raceLoaded || !Race::StartLocal()) { Abort("The local race could not start."); return; }
    Hud::HideGame(false);
    raceStartedAt=Host::Time();
    Phase(RACING);
    window.visible=false;
}

void GroupControl(const string &in from,array<string>@ p) {
    if(p.length()==0 || phase==STOPPED) return;
    if(p[0]=="START") {
        if(from!=Together::LobbyOwnerId() || Hosting() || sessionActive || !Compatible() || p.length()!=6 || p[3]!=Roster() || p[4].length()>3 || p[4].findFirstNotOf("0123456789")>=0 || parseInt(p[4])<1 || parseInt(p[4])>100 || p[2].length()>3 || p[2].findFirstNotOf("0123456789")>=0 || parseInt(p[2])<1 || parseInt(p[2])>600 || p[5].length()>3 || p[5].findFirstNotOf("0123456789")>=0 || parseInt(p[5])<10 || parseInt(p[5])>600) {Abort("Invalid party start or roster.");return;}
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
    if (p[0]=="READY" && p.length()==4 && (phase==BUILD_LOADING || phase==BUILD || phase==RACE_LOADING || phase==RACING)) {
        sender.ready=true; sender.readyHash=p[3];
        if (mapHash!="" && sender.readyHash!=mapHash) Abort("A participant loaded a different track.");
        return;
    }
    if (p[0]=="GO" && p.length()==3 && fromHost && phase==RACE_LOADING && Me().ready) {
        goQueued=true;
        return;
    }
    if (p[0]=="DNF" && p.length()==3 && (phase==RACE_LOADING || phase==RACING) && !sender.terminal) {
        sender.terminal=true;
        return;
    }
    if (p[0]=="REPLAY_READY" && p.length()==3 && (phase==RACING || phase==REPLAY_LOADING)) {
        sender.replayReady=true;
        return;
    }
    if (p[0]=="REPLAY_FAILED" && p.length()==3 &&
        (phase==RACING || phase==REPLAY_LOADING || phase==WATCHING)) {
        if (Hosting()) replayFailed=true;
        return;
    }
    if (p[0]=="WATCH" && p.length()==3 && fromHost && phase==REPLAY_LOADING) {
        if (!replayFailed && Me().replayReady) StartPlayback();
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
    Abort("Unexpected party phase message.");
}

void AdvanceParty() {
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
        runClockStart=now;
        CaptureRaceSample(0);
    }
    if (Race::IsActive() && Race::RunId()>=0 && Race::RunId()!=startedRun) {
        Abort("The race started a new attempt.");
        return;
    }
    if (startedRun<0) {
        if (now-raceStartedAt>12) Abort("The local race did not start.");
        return;
    }
    double elapsed=PartyRaceElapsed();
    if (Race::IsComplete() && elapsed<=raceSeconds) {
        string recording=FinishRecording(elapsed);
        if (recording=="") {
            Abort("A completed run had too few replay samples.");
            return;
        }
        p.finish=elapsed; p.replay=recording; p.terminal=true;
        SendBlob("R",formatFloat(elapsed,"",0,6)+"\n"+recording);
    } else if (elapsed>=raceSeconds) {
        p.terminal=true;
        Enqueue("DNF|"+session+"|"+roundNumber);
    } else if (Race::IsActive()) CaptureRaceSample(elapsed);
    if (p.terminal) {
        ClearRunSamples();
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
        replayPlanned=false;
        ShowPlayback();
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
    array<string> names, recordings;
    for (uint i=0; i<players.length(); i++) {
        Participant@ p=players[i];
        if (p.finish<=0) continue;
        p.ghost=int(names.length());
        names.insertLast(p.name);
        recordings.insertLast(p.replay);
    }
    replayPlanned=names.length()>=2;
    Phase(REPLAY_LOADING);
    if (forceResults) { ShowResultsOnly(); return; }
    if (Hosting() && replayFailed) { HostShowResults(); return; }
    if (replayPlanned && !Replay::PrepareGhosts(names,recordings)) {
        ReportReplayFailure("could not load: "+Replay::GhostError());
    }
    Log::Info("PARTY finished players="+names.length());
}

void StartPlayback() {
    if (replayPlanned && !Replay::StartGhosts()) {
        ReportReplayFailure("could not start: "+Replay::GhostError());
        return;
    }
    ShowPlayback();
    Phase(WATCHING);
    resultHoldAt=replayPlanned?-1:Host::Time();
    replayLastClock=0;
    replayLastProgress=Host::Time();
    if (replayPlanned) Log::Info("PARTY ghosts="+Replay::GhostCount());
}

void ShowResults(double now) {
    double clock=Replay::GhostTime();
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
        if (p.finish<=0) { shown+=p.name+" - DNF (time limit)\n"; continue; }
        if (!revealAll && clock+0.001<Replay::GhostDuration(p.ghost)) { allShown=false; continue; }
        int rank=1;
        bool tie=false;
        for (uint j=0; j<players.length(); j++) {
            if (i==j || players[j].finish<=0) continue;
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
    else if (now-phaseSince>raceSeconds+180) Abort("A participant did not finish showing results.");
}

void RestoreBuildChoice() {
    if (ownPlaced) {
        int index;
        array<double> transform;
        if (DecodePlacement(Me().piece,index,transform)) SpawnOffer(index,transform);
        return;
    }
    if (selected<0 || draftTransform.length()!=9) { selected=-1; return; }
    pieceId=SpawnOffer(offers[selected],draftTransform);
    if (pieceId<0) selected=-1;
}

void GroupRound() {
    double now=Host::Time();
    if (phase==BUILD_LOADING) {
        if (Host::MapNumber()!=openingMap && Editor::IsOpen() && !Editor::IsTesting() &&
            int(Editor::Pieces().length())==basePieceCount+int(additions.length())) {
            raceFile=RemoveMap(raceFile);
            fixedPieces=Editor::Pieces();
            Hud::HideEditor(true);
            SelectOffers();
            if (recoveringBuild) {
                RestoreBuildChoice();
                buildDeadline=Max(buildDeadline,now+10);
                recoveringBuild=false;
                Notice("Back in build mode. Use the Party Mode panel to lock in your object.");
            } else buildDeadline=now+buildSeconds;
            Phase(BUILD);
        } else if (now-phaseSince>60) Abort("The build phase did not load.");
    }
    if (phase==BUILD) {
        if (!Editor::IsOpen() || Editor::IsTesting()) {
            if (buildRecoveryAt<0) buildRecoveryAt=now+0.5;
            if (now>=buildRecoveryAt) {
                recoveringBuild=true;
                buildRecoveryAt=-1;
                if (!OpenBuild()) { Abort("The round could not return to the editor."); return; }
                Phase(BUILD_LOADING);
                window.visible=true;
                Log::Info("PARTY reopening build after the native editor test");
            }
            return;
        }
        buildRecoveryAt=-1;
        if (!ownPlaced && selected>=0 && now-lastDraftRead>=0.15) {
            array<double> transform;
            if (ReadOfferTransform(transform)) {
                ClampOfferScale(transform);
                draftTransform=transform;
            }
            lastDraftRead=now;
        }
        if (!ownPlaced && now>=buildDeadline) {
            GroupSubmit();
            if (!ownPlaced) { Abort("No valid object was placed before the deadline."); return; }
        }
        if (All(0) && TransportIdle()) {
            for (uint i=0; i<players.length(); i++) {
                string item=MapItem(players[i].piece);
                if (item=="") { Abort("Could not assemble the round map."); return; }
                additions.insertLast(item);
            }
            if (!OpenRoundRace()) { Abort("The round map could not open."); return; }
            Log::Info("PARTY map="+mapHash+" items="+(basePieceCount+int(additions.length())));
        } else if (now-phaseSince>buildSeconds+90) Abort("Not all participants placed an object.");
    }
    if (phase==RACE_LOADING) {
        bool localRace=Race::OnTrack() && !Editor::IsOpen() && Race::TrackKey()==expectedRaceKey;
        if (localRace && (Race::IsActive() || Race::IsComplete()) && !raceReloading) {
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
            Hud::HideGame(true);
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
        if (All(2)) PrepareResults();
        else if (now-raceStartedAt>raceSeconds+180) Abort("Not all participant results arrived.");
    }
    if (phase==REPLAY_LOADING) {
        if (forceResults) ShowResultsOnly();
        else if (Hosting() && (replayFailed || now-phaseSince>REPLAY_LOAD_LIMIT)) HostShowResults();
        else if (!Me().replayReady && !replayFailed && (!replayPlanned || Replay::GhostsReady())) {
            Me().replayReady=true;
            Enqueue("REPLAY_READY|"+session+"|"+roundNumber);
        }
        if (phase==REPLAY_LOADING && Hosting() && !replayFailed && All(3) && TransportIdle()) {
            Enqueue("WATCH|"+session+"|"+roundNumber);
            StartPlayback();
        } else if (phase==REPLAY_LOADING && now-phaseSince>120) Abort("The host did not start the replay or results.");
    }
    if (phase==WATCHING) {
        if (forceResults) ShowResultsOnly();
        else if (Hosting() && replayFailed) HostShowResults();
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
    SyncParticipants();if(phase==STOPPED) return;
    if(current!="" && !Hosting() && !sessionActive) {
        string count=Together::LobbyData("party_rounds");
        if(count.length()>0 && count.length()<=3 && count.findFirstNotOf("0123456789")<0 && parseInt(count)>=1 && parseInt(count)<=100) roundLimit=parseInt(count);
        string shared=Together::LobbyData("party_race_seconds");if(shared.length()>0 && shared.length()<=3 && shared.findFirstNotOf("0123456789")<0 && parseInt(shared)>=1 && parseInt(shared)<=600) raceSeconds=parseInt(shared);
        string build=Together::LobbyData("party_build_seconds");if(build.length()>0 && build.length()<=3 && build.findFirstNotOf("0123456789")<0 && parseInt(build)>=10 && parseInt(build)<=600) buildSeconds=parseInt(build);
    }
    if(current!="" && !sessionActive && Host::Time()-lastHello>3) {Together::SendPluginMessage("H7|"+VERSION);lastHello=Host::Time();}
    ReceiveTransport();
    if(start.Clicked()) {
        if(!Hosting() || !Compatible()) Notice("A party needs 2–4 players with the same plugin version.");
        else {noticeUntil=0;string token=Data::Digest(Together::LobbyId()+"|"+Host::Time()).substr(0,24);Enqueue("START|"+token+"|"+raceSeconds+"|"+Roster()+"|"+roundLimit+"|"+buildSeconds);Begin(token);}
    }
    if (nextRound.Clicked()) HostAdvanceParty();
    if (showResultsButton.Clicked()) HostShowResults();
    if(phase==BUILD && !ownPlaced && Editor::IsOpen() && !Editor::IsTesting()) {
        for(uint i=0;i<3;i++) if(choices[i].Clicked() && selected<0) {if(!ChooseOffer(int(i))) Notice("The selected object could not be placed.");}
        if (resetScale.Clicked() && !ResetOfferScale()) Notice("Could not reset the selected object.");
        if(commit.Clicked()) GroupSubmit();
    }
    if (readyButton.Clicked() && phase==RACE_LOADING && raceLoaded && !Me().ready) {
        Me().ready=true;
        Me().readyHash=mapHash;
        Enqueue("READY|"+session+"|"+roundNumber+"|"+mapHash);
    }
    if(sessionActive && phase!=STOPPED) GroupRound();
    PumpTransport();if(Host::Time()-lastUi>0.2) {lastUi=Host::Time();Refresh();}
}
