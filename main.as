// One party, repeated local races of the same cumulative PROTOTIP snapshot.
const string VERSION = "0.5.1";
const double RESULTS_HOLD_SECONDS = 5;
const int MENU=0, BUILD_LOADING=1, BUILD=2, RACE_LOADING=3, RACING=5, REPLAY_LOADING=6, WATCHING=7, STOPPED=8;
const int PARTY_DONE=13;
int roundLimit=10;
int buildSeconds=60;
UI::Text@ roundsLabel;
UI::TextInput@ roundsInput;
UI::Button@ roundsApply;
array<UI::Button@> roundsPresets(3);
UI::Text@ buildLabel;
UI::TextInput@ buildInput;
UI::Button@ buildApply;
array<UI::Button@> buildPresets(3);
double Max(double a,double b) { return a>b?a:b; }
UI::Window@ window;
UI::FooterButton@ menu;
UI::FooterButton@ footer;
UI::Text@ status;
UI::Text@ detail;
UI::Text@ result;
UI::Window@ raceHud;
UI::Text@ remainingText;
UI::Text@ durationLabel;
UI::TextInput@ durationInput;
UI::Button@ durationApply;
array<UI::Button@> durationPresets(3);
int raceSeconds=60;
UI::TextInput@ code;
UI::Button@ create;
UI::Button@ readyButton;
UI::Button@ invite;
UI::Button@ copyCode;
UI::Button@ joinButton;
UI::Button@ start;
UI::Button@ leave;
UI::Button@ commit;
UI::Button@ resetScale;
UI::Button@ showResultsButton;
UI::Button@ skipReplay;
UI::Button@ nextRound;
UI::Text@ buildLegend;
array<UI::Button@> choices(3);
array<UI::Image@> choiceIcons(3);
int phase=MENU, roundNumber=0, selected=-1;
string session, ownerId, lobbyId, errorText, mapHash, notice;
double noticeUntil=0, phaseSince=0, buildDeadline=0, lastHello=-100, lastUi=-100, leftSince=-1;
bool sessionActive=false, ownPlaced=false, nextRoundQueued=false;
int appliedLayout=-1;

bool Hosting() { return Together::IsLobbyOwner(); }
bool CanSetDuration() { return phase==MENU && (Together::LobbyState()!="in lobby" || Hosting()); }
void SetDuration(int seconds)
{
    if (!CanSetDuration()) return;
    if (seconds<1 || seconds>600) { Notice("Enter a whole number from 1 to 600 seconds."); return; }
    raceSeconds=seconds; durationInput.value=""+seconds;
    if (Hosting()) Together::SetLobbyData("party_race_seconds",""+seconds);
}
void SetRounds(int count)
{
    if (!CanSetDuration()) return;
    if (count<1 || count>100) { Notice("Enter a whole number from 1 to 100 rounds."); return; }
    roundLimit=count; roundsInput.value=""+count;
    if (Hosting()) Together::SetLobbyData("party_rounds",""+count);
}
void SetBuildDuration(int seconds)
{
    if (!CanSetDuration()) return;
    if (seconds<10 || seconds>600) { Notice("Enter a whole number from 10 to 600 seconds."); return; }
    buildSeconds=seconds; buildInput.value=""+seconds;
    if (Hosting()) Together::SetLobbyData("party_build_seconds",""+seconds);
}
void ApplyBuildDuration()
{
    string text=buildInput.typed;
    if (text=="" || text.length()>3 || text.findFirstNotOf("0123456789")>=0) { Notice("Enter a whole number from 10 to 600 seconds."); return; }
    SetBuildDuration(parseInt(text));
}
void ApplyRounds()
{
    string text=roundsInput.typed;
    if (text=="" || text.length()>3 || text.findFirstNotOf("0123456789")>=0) { Notice("Enter a whole number from 1 to 100 rounds."); return; }
    SetRounds(parseInt(text));
}
void ApplyDuration()
{
    string text=durationInput.typed;
    if (text=="" || text.findFirstNotOf("0123456789")>=0 || text.length()>3) { Notice("Enter a whole number from 1 to 600 seconds."); return; }
    SetDuration(parseInt(text));
}
void Notice(const string &in text)
{
    notice=text; noticeUntil=Host::Time()+8;
}
void Phase(int value)
{
    phase=value; phaseSince=Host::Time(); lastUi=-100;
    if (value==RACE_LOADING) result.text="";
    Log::Info("PARTY phase=" + value + " round=" + roundNumber);
}
void Abort(const string &in reason)
{
    if (phase==STOPPED) return;
    errorText=reason; Phase(STOPPED);
    ResetTransport();
    CloseCourse(true);
    Together::LeaveLobby();
    sessionActive=false;
    Hud::HideGame(false);
    raceHud.visible=false;
    Log::Error("PARTY stopped: " + reason);
    window.visible=true;
}
void NewRound(int number)
{
    string previous=result.text;
    int previousRound=roundNumber;
    roundNumber=number;
    selected=-1;
    ownPlaced=false;
    nextRoundQueued=false;
    mapHash="";
    result.text=number>1 && previous!="" ? "Previous round "+previousRound+":\n"+previous : "";
    GroupNewRound();
    if (!OpenBuild()) { Abort("The round could not open in the track editor."); return; }
    Phase(BUILD_LOADING);
    window.visible=true;
}
void Begin(const string &in token)
{
    if (!LoadCourse() || !LoadCatalogue()) { Abort("PROTOTIP or the object catalogue could not load."); return; }
    session=token;
    ownerId=Together::LobbyOwnerId();
    sessionActive=true;
    NewRound(1);
}
void Refresh()
{
    Participant@ mine=Me();
    bool myResult=mine !is null && mine.terminal;
    int playerResults=0;
    for (uint i=0; i<players.length(); i++) if (players[i].terminal) playerResults++;
    bool showRaceHud=phase==RACING && !myResult;
    if (raceHud.visible!=showRaceHud) raceHud.visible=showRaceHud;
    if (showRaceHud)
    {
        string remaining="TIME LEFT  "+int(Math::ceil(Max(0.0,raceSeconds-PartyRaceElapsed())))+" s";
        if (remainingText.text!=remaining) remainingText.text=remaining;
    }
    durationLabel.text="Race duration: "+raceSeconds+" s"+(CanSetDuration()?" (1-600 s)":"");
    durationLabel.visible=phase==MENU;
    durationInput.visible=CanSetDuration(); durationApply.visible=CanSetDuration();
    for (uint i=0;i<3;i++) durationPresets[i].visible=CanSetDuration();
    roundsLabel.text="Multiplayer rounds: "+roundLimit+(CanSetDuration()?" (1-100)":"");
    roundsLabel.visible=phase==MENU;
    roundsInput.visible=CanSetDuration(); roundsApply.visible=CanSetDuration();
    for(uint i=0;i<3;i++) roundsPresets[i].visible=CanSetDuration();
    buildLabel.text="Build duration: "+buildSeconds+" s"+(CanSetDuration()?" (10-600 s)":"");
    buildLabel.visible=phase==MENU;
    buildInput.visible=CanSetDuration(); buildApply.visible=CanSetDuration();
    for(uint i=0;i<3;i++) buildPresets[i].visible=CanSetDuration();
    string text="Ballest Party Mode\n";
    if (phase==MENU) {
        text+=Together::LobbyState()=="in lobby" ? "Party: "+players.length()+"/4 players (2 required)" : "Create a party or join friends.";
        if (Together::LobbyState()=="in lobby") for(uint i=0;i<players.length();i++) {
            PartyLink@ link=players[i].id==Together::OwnId()?null:Link(players[i].id);
            bool connected=players[i].id==Together::OwnId() || (link !is null && link.version==VERSION && Host::Time()-link.seen<=15);
            text+="\n"+(i==0?"HOST  ":"PLAYER  ")+players[i].name+(players[i].id==Together::OwnId()?" (you)":"")+(connected?" - ready":" - connecting");
        }
    }
    if (phase==BUILD_LOADING) text+="Loading PROTOTIP - Round "+roundNumber+"/"+roundLimit;
    if (phase==BUILD) text+="Round "+roundNumber+"/"+roundLimit+" - "+(ownPlaced?"Waiting for all participants":"Choose and place one object: "+int(Math::ceil(Max(0.0,buildDeadline-Host::Time())))+" s");
    if (phase==RACE_LOADING) text+=!raceLoaded?"Loading the race...":mine.ready?"Waiting for everyone to be Ready":"Ready to race?";
    if (phase==RACING) text+=!myResult ? "Race to the finish" : (mine.finish<=0?"Time limit reached - DNF":"Run complete")+"\nWaiting for all participants. Results are hidden.";
    if (phase==REPLAY_LOADING) text+="Preparing the replay...";
    if (phase==WATCHING) text+="Round "+roundNumber+"/"+roundLimit+(resultHoldAt>=0?" - Results":" - Replay");
    if (phase==PARTY_DONE) text+="Party complete - "+roundLimit+" rounds";
    if (phase==STOPPED) text+="Party ended: "+errorText;
    if (status.text!=text) status.text=text;
    bool inMenu=phase==MENU;
    bool showCreate=inMenu && Together::LobbyState()!="in lobby";
    bool showInvite=inMenu && Hosting(), showCopy=inMenu && Together::LobbyState()=="in lobby";
    bool showStart=inMenu && Hosting(), showLeave=Together::LobbyState()=="in lobby" || phase==STOPPED;
    if (create.visible!=showCreate) create.visible=showCreate;
    if (invite.visible!=showInvite) invite.visible=showInvite;
    if (copyCode.visible!=showCopy) copyCode.visible=showCopy;
    if (code.visible!=inMenu) code.visible=inMenu;
    if (joinButton.visible!=inMenu) joinButton.visible=inMenu;
    if (start.visible!=showStart) start.visible=showStart;
    if (leave.visible!=showLeave) leave.visible=showLeave;
    for (uint i=0;i<3;i++)
    {
        bool showChoice=phase==BUILD && selected<0 && !ownPlaced;
        if (choices[i].visible!=showChoice) choices[i].visible=showChoice;
        if (choiceIcons[i].visible!=(showChoice && choiceIcons[i].path!="")) choiceIcons[i].visible=showChoice && choiceIcons[i].path!="";
    }
    bool showCommit=phase==BUILD && selected>=0 && !ownPlaced;
    if (commit.visible!=showCommit) commit.visible=showCommit;
    resetScale.visible=showCommit;
    readyButton.visible=phase==RACE_LOADING && raceLoaded && !mine.ready;
    showResultsButton.visible=Hosting() && All(2) &&
        (phase==REPLAY_LOADING || (phase==WATCHING && replayPlanned && resultHoldAt<0));
    skipReplay.visible=phase==WATCHING && replayPlanned && resultHoldAt<0;
    nextRound.visible=phase==WATCHING && Hosting() && All(4) && roundNumber<roundLimit;
    buildLegend.visible=phase==BUILD;
    string help;
    if (phase==MENU) help=Compatible()?"Players connected. The host can start the party.":"Invite friends or enter an invite code. 2-4 players including the host.";
    else if (phase==BUILD) help=ownPlaced?"Object locked. Everyone's objects appear on the shared race map.":"Move, rotate and scale your object. Lock in applies the 90-110% limit.";
    else if (phase==RACE_LOADING && raceLoaded) help="Use Ready here. The race starts when everyone is ready.";
    else if (phase==RACING && myResult) help="Results and recordings received: "+playerResults+"/"+players.length()+".";
    else if (phase==REPLAY_LOADING) help="Loading everyone's ghosts. If playback is unavailable, the round continues with results.";
    else if (phase==WATCHING && resultHoldAt>=0)
        help=(roundNumber>=roundLimit?"Session complete in ":"Next round in ")+int(Math::ceil(Max(0.0,RESULTS_HOLD_SECONDS-(Host::Time()-resultHoldAt))))+" s.";
    else if (phase==WATCHING) {
        int votes=0; for(uint i=0;i<players.length();i++) if(players[i].skip) votes++;
        help="Placings appear as each ghost crosses the finish. Skip replay: "+votes+"/"+players.length()+" votes.";
    }
    else if (phase==PARTY_DONE) help="Final round results. Select End Party to return to the main menu.";
    else if (showRaceHud) help="Retry as often as you need. Your clock keeps running.";
    else help="Rounds continue automatically.";
    if (phase==MENU && Together::LobbyState()!="none" && Together::LobbyState()!="in lobby")
        help="Connecting: "+Together::LobbyState();
    if (Host::Time()<noticeUntil && phase!=STOPPED) help=notice;
    if (detail.text!=help) detail.text=help;
    bool compactReplay=phase==WATCHING || phase==PARTY_DONE;
    int wantedLayout=compactReplay?1:0;
    if (appliedLayout!=wantedLayout && compactReplay)
    {
        window.SetAnchor(1,0.04f); window.SetPivot(1,0); window.SetOffset(-24,0);
        status.SetWidth(380); detail.SetWidth(380); result.SetWidth(380);
    }
    else if (appliedLayout!=wantedLayout)
    {
        window.SetAnchor(0.5f,0.08f); window.SetPivot(0.5f,0); window.SetOffset(0,0);
        status.SetWidth(600); detail.SetWidth(600); result.SetWidth(600);
    }
    appliedLayout=wantedLayout;
    // The native editor already owns its cursor. Requesting another UI cursor
    // changes input mode and locks its free camera, so leave it alone in BUILD.
    UI::SetCursorVisible(window.visible && phase!=BUILD);
}
void Main()
{
    @window=UI::CreateWindow(); window.SetAnchor(0.5f,0.08f); window.SetPivot(0.5f,0);
    window.SetBackground(0.035f,0.05f,0.075f,0.95f); window.SetPadding(20,16);
    @status=window.AddText("Ballest Party Mode",22); window.NewRow();
    @detail=window.AddText("",15); window.NewRow();
    status.SetWidth(600); status.SetWrap(true); detail.SetWidth(600); detail.SetWrap(true);
    @create=window.AddButton("Host Party"); @invite=window.AddButton("Invite Friend"); @copyCode=window.AddButton("Copy Invite Code"); window.NewRow();
    @durationLabel=window.AddText("Race duration: 60 s",17); window.NewRow();
    @durationPresets[0]=window.AddButton("30 s"); @durationPresets[1]=window.AddButton("60 s"); @durationPresets[2]=window.AddButton("90 s");
    @durationInput=window.AddTextInput(100,"Seconds"); durationInput.clearOnSubmit=false; durationInput.value="60";
    @durationApply=window.AddButton("Apply"); window.NewRow();
    @roundsLabel=window.AddText("Multiplayer rounds: 10",17); window.NewRow();
    @roundsPresets[0]=window.AddButton("5 rounds"); @roundsPresets[1]=window.AddButton("10 rounds"); @roundsPresets[2]=window.AddButton("20 rounds");
    @roundsInput=window.AddTextInput(100,"Rounds"); roundsInput.clearOnSubmit=false; roundsInput.value="10";
    @roundsApply=window.AddButton("Set Rounds"); window.NewRow();
    @buildLabel=window.AddText("Build duration: 60 s",17); window.NewRow();
    @buildPresets[0]=window.AddButton("30 s"); @buildPresets[1]=window.AddButton("60 s"); @buildPresets[2]=window.AddButton("120 s");
    @buildInput=window.AddTextInput(100,"Seconds"); buildInput.clearOnSubmit=false; buildInput.value="60";
    @buildApply=window.AddButton("Set Build Time"); window.NewRow();
    @code=window.AddTextInput(400,"BPM1: invite code"); code.clearOnSubmit=false; @joinButton=window.AddButton("Join Party"); window.NewRow();
    @start=window.AddButton("Start"); @leave=window.AddButton("End Party"); window.NewRow();
    for (uint i=0;i<3;i++) { @choiceIcons[i]=window.AddImage("",32,32); @choices[i]=window.AddButton("Object "+(i+1)); }
    window.NewRow(); @buildLegend=window.AddText("EDITOR CONTROLS   W  Move    E  Rotate    R  Scale",17); window.NewRow();
    @commit=window.AddButton("Lock in object"); @resetScale=window.AddButton("Reset scale"); @readyButton=window.AddButton("Ready"); @skipReplay=window.AddButton("Vote to Skip Replay"); @showResultsButton=window.AddButton("Show results"); @nextRound=window.AddButton("Next Round"); window.NewRow(); @result=window.AddText("",21);
    @menu=UI::AddMenuButton("ballest party mode"); @footer=UI::AddFooterButton("party mode"); window.visible=false;
    @raceHud=UI::CreateWindow(); raceHud.SetAnchor(0.5f,0.095f); raceHud.SetPivot(0.5f,0); raceHud.SetOffset(0,0);
    raceHud.SetBackground(0.035f,0.05f,0.075f,0.85f); raceHud.SetPadding(14,10);
    @remainingText=raceHud.AddText("TIME LEFT  60 s",26); raceHud.visible=false;
    Refresh();
}
void JoinCode()
{
    string value=code.typed;
    while (value.length()>0 && " \t\r\n".findFirst(value.substr(0,1))>=0) value=value.substr(1);
    while (value.length()>0 && " \t\r\n".findFirst(value.substr(value.length()-1,1))>=0) value=value.substr(0,value.length()-1);
    if (value.findFirst("BPM1:")==0) value=value.substr(5);
    if (value=="" || value.findFirstNotOf("0123456789")>=0) { Notice("Enter the BPM1: invite code from your friend."); return; }
    noticeUntil=0;
    Together::JoinLobby(value);
}
void Update(float dt)
{
    bool loading=phase==BUILD_LOADING || phase==RACE_LOADING;
    if (sessionActive && !loading && UI::MainMenuShown() && !Race::OnTrack())
    {
        CloseCourse(false); Together::LeaveLobby(); ResetTransport();
        sessionActive=false; session=""; lobbyId="";
        ownerId=""; errorText=""; result.text="";
        noticeUntil=0; Phase(MENU); window.visible=false; raceHud.visible=false; UI::SetCursorVisible(false);
        Log::Info("PARTY HF2 native Exit ended the party");
        return;
    }
    if (menu.Clicked() || footer.Clicked()) window.visible=!window.visible;
    if (CanSetDuration())
    {
        for (uint i=0;i<3;i++) if (durationPresets[i].Clicked()) SetDuration(int(i+1)*30);
        if (durationApply.Clicked() || durationInput.Submitted()) ApplyDuration();
        for(uint i=0;i<3;i++) if(roundsPresets[i].Clicked()) SetRounds(i==0?5:i==1?10:20);
        if(roundsApply.Clicked() || roundsInput.Submitted()) ApplyRounds();
        for(uint i=0;i<3;i++) if(buildPresets[i].Clicked()) SetBuildDuration(i==0?30:i==1?60:120);
        if(buildApply.Clicked() || buildInput.Submitted()) ApplyBuildDuration();
    }
    if (skipReplay.Clicked() && phase==WATCHING && replayPlanned && resultHoldAt<0)
    {
        Participant@ mine=Me();
        if (mine !is null && !mine.skip) { mine.skip=true; Enqueue("SKIP|"+session+"|"+roundNumber); }
    }
    if (leave.Clicked())
    {
        CloseCourse(true); Together::LeaveLobby(); ResetTransport();
        sessionActive=false; session=""; lobbyId="";
        ownerId=""; errorText=""; result.text="";
        noticeUntil=0; nextRoundQueued=false; Phase(MENU); window.visible=false; raceHud.visible=false; UI::SetCursorVisible(false);
        Log::Info("PARTY HF3 End Party requested main menu");
        return;
    }
    GroupUpdate();
}
void OnDisabled() { UI::SetCursorVisible(false); CloseCourse(sessionActive); Together::LeaveLobby(); }
