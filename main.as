// One party, repeated local races of the same cumulative PROTOTIP snapshot.
const string VERSION="0.6.7";
const string GAME_FONT = "/Game/UI/Fonts/CocogoosePro.CocogoosePro";
const double RESULTS_HOLD_SECONDS = 5;
const int MIN_BUILD_SECONDS=5;
const int MAX_RACE_SECONDS=180;
const int MENU=0, BUILD_LOADING=1, BUILD=2, RACE_LOADING=3, RACING=5, REPLAY_LOADING=6, WATCHING=7, STOPPED=8;
const int PARTY_DONE=13;
int roundLimit=10;
int buildSeconds=60;
UI::Text@ roundsLabel;
UI::Text@ mapLabel;
UI::Button@ mapButton;
UI::Text@ scaleLabel;
UI::Button@ scaleButton;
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
UI::Text@ lobbyRoster;
UI::Text@ detail;
UI::Text@ result;
UI::Window@ timerHud;
UI::Window@ picker;
UI::Window@ confirmEnd;
UI::Window@ raceVotePanel;
UI::Text@ remainingText;
UI::Text@ raceVoteStatus;
UI::Text@ raceCursorHint;
UI::Text@ pickerTitle;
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
UI::Button@ closeEnded;
UI::Button@ closeMenu;
UI::Button@ cancelLeave;
UI::Button@ confirmLeave;
UI::Button@ raceLeave;
UI::Text@ confirmQuestion;
UI::Button@ commit;
UI::Button@ resetScale;
UI::Button@ scaleDown;
UI::Button@ scaleUp;
UI::Button@ showResultsButton;
UI::Button@ skipReplay;
UI::Button@ skipRace;
UI::Button@ giveUp;
double giveUpArmedUntil=-1;
bool giveUpQueued=false;
UI::Button@ nextRound;
UI::Text@ buildLegend;
array<UI::Text@> choiceLabels(3);
array<UI::Button@> choicePreviews(3);
int phase=MENU, roundNumber=0, selected=-1;
string session, ownerId, lobbyId, errorText, mapHash, notice;
double noticeUntil=0, phaseSince=0, buildDeadline=0, lastHello=-100, lastUi=-100, leftSince=-1;
bool sessionActive=false, ownPlaced=false, nextRoundQueued=false;
bool racePauseUi=false, racePanelCursor=false;
double hostEndAt=-1, exitSeenAt=-1;
int appliedLayout=-1;

// During a party the original host stays the host. Steam can hand lobby ownership to a
// guest when the host drops; that guest must not start issuing host commands.
bool Hosting() { return sessionActive?ownerId==Together::OwnId():Together::IsLobbyOwner(); }
bool CanEndParty()
{
    return phase!=STOPPED && Together::LobbyState()=="in lobby" && Hosting() &&
        (!sessionActive || ownerId==Together::OwnId());
}
bool CanLeaveParty()
{
    return phase!=STOPPED && Together::LobbyState()=="in lobby" && hostEndAt<0;
}
bool CanSetDuration() { return phase==MENU && (Together::LobbyState()!="in lobby" || Hosting()); }

void ToggleScaleMode() {
    if (!CanSetDuration()) return;
    scaleUnlimited=!scaleUnlimited;
    if (Hosting()) Together::SetLobbyData("party_scale",scaleUnlimited?"1":"0");
    Refresh();
}

void NextMap() {
    if (!CanSetDuration()) return;
    mapChoice=(mapChoice+1)%int(MAP_FILES.length());
    if (Hosting()) Together::SetLobbyData("party_map",""+mapChoice);
    Refresh();
}
void SetDuration(int seconds)
{
    if (!CanSetDuration()) return;
    if (seconds<1 || seconds>MAX_RACE_SECONDS) { Notice("Enter a whole number from 1 to "+MAX_RACE_SECONDS+" seconds."); return; }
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
    if (seconds<MIN_BUILD_SECONDS || seconds>600) { Notice("Enter 5-600 seconds."); return; }
    buildSeconds=seconds; buildInput.value=""+seconds;
    if (Hosting()) Together::SetLobbyData("party_build_seconds",""+seconds);
}
void ApplyBuildDuration()
{
    string text=buildInput.typed;
    if (text=="" || text.length()>3 || text.findFirstNotOf("0123456789")>=0) { Notice("Enter 5-600 seconds."); return; }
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
    if (text=="" || text.findFirstNotOf("0123456789")>=0 || text.length()>3) { Notice("Enter a whole number from 1 to "+MAX_RACE_SECONDS+" seconds."); return; }
    SetDuration(parseInt(text));
}
string FormatSpeed(double v) {
    int tenths=int(Math::floor(v*10+0.5));
    return ""+(tenths/10)+"."+(tenths%10);
}

void Notice(const string &in text)
{
    notice=text; noticeUntil=Host::Time()+8;
}
void Phase(int value)
{
    if (phase==BUILD && value!=BUILD) ClearBuildPreviews();
    phase=value; phaseSince=Host::Time(); lastUi=-100;
    if (value==RACE_LOADING) result.text="";
    if (value!=RACING) {
        raceVotePanel.visible=false;
        racePauseUi=false;
        racePanelCursor=false;
    }
    Log::Info("PARTY phase=" + value + " round=" + roundNumber);
}
void Abort(const string &in reason, bool unexpected=true)
{
    if (phase==STOPPED) return;
    errorText=reason; Phase(STOPPED);
    ResetTransport();
    CloseCourse(true);
    Together::LeaveLobby();
    sessionActive=false;
    Hud::HideGame(false);
    timerHud.visible=false;
    picker.visible=false;
    confirmEnd.visible=false;
    podium.visible=false;
    hostEndAt=-1;
    if (unexpected) Log::Error("PARTY stopped: " + reason);
    else Log::Info("PARTY closed: " + reason);
    window.visible=true;
    Refresh();
}
void StopParty(const string &in reason) { Abort(reason,false); }

void ReturnToMenu(bool closeCourse=true)
{
    CloseCourse(closeCourse); Together::LeaveLobby(); ResetTransport();
    sessionActive=false; session=""; lobbyId="";
    ownerId=""; errorText=""; result.text="";
    noticeUntil=0; nextRoundQueued=false; hostEndAt=-1;
    Phase(MENU); window.visible=false; timerHud.visible=false; confirmEnd.visible=false;
    picker.visible=false; podium.visible=false; UI::SetCursorVisible(false);
}

void AnnouncePartyEnd()
{
    if (!sessionActive || !CanEndParty()) { ReturnToMenu(); return; }
    hostEndAt=Host::Time()+1.5;
    Together::SetLobbyData("party_ended",session);
    confirmEnd.visible=false;
    lastUi=-100;
    Refresh();
}
void NewRound(int number)
{
    roundNumber=number;
    selected=-1;
    ownPlaced=false;
    nextRoundQueued=false;
    mapHash="";
    result.text="";
    GroupNewRound();
    if (!OpenBuild()) { Abort("The round could not open in the track editor."); return; }
    Phase(BUILD_LOADING);
    window.visible=true;
}
void Begin(const string &in token)
{
    if (!LoadCourse() || !LoadCatalogue()) { Abort(MAP_NAMES[mapChoice]+" or the object catalogue could not load."); return; }
    Log::Info("PARTY course="+MAP_NAMES[mapChoice]+" size="+(scaleUnlimited?"unlimited":"limited"));
    session=token;
    ownerId=Together::LobbyOwnerId();
    sessionActive=true;
    ResetStandings();
    // Late joiners cannot take part in a running party.
    if (ownerId==Together::OwnId()) Together::SetLobbyJoinable(false);
    lastFrameAt=Host::Time(); lastHeartbeat=-100;
    for (uint i=0;i<links.length();i++) links[i].heard=Host::Time();
    for (uint i=0;i<players.length();i++) players[i].missingSince=-1;
    NewRound(1);
}
void Refresh()
{
    Participant@ mine=Me();
    bool myResult=mine !is null && mine.terminal;
    int playerResults=0;
    for (uint i=0; i<players.length(); i++) if (players[i].terminal) playerResults++;
    bool showRaceHud=phase==RACING && !myResult;
    string round="Round "+roundNumber+"/"+roundLimit;
    double now=Host::Time();
    string remaining;
    if (phase==BUILD && !ownPlaced) remaining=round+"   |   Build  "+int(Math::ceil(Max(0.0,buildDeadline-now)))+" s";
    if (showRaceHud) remaining=round+"   |   "+int(Math::ceil(Max(0.0,raceSeconds-PartyRaceElapsed())))+" s left";
    if (phase==WATCHING && resultHoldAt>=0) remaining=(roundNumber>=roundLimit?"Party complete in ":"Next round in ")+
        int(Math::ceil(Max(0.0,RESULTS_HOLD_SECONDS-(now-resultHoldAt))))+" s";
    if (timerHud.visible!=(remaining!="")) timerHud.visible=remaining!="";
    if (remainingText.text!=remaining) remainingText.text=remaining;
    bool voteOpen=CanVoteSkipRace();
    bool raceExitOpen=phase==RACING && !myResult && CanLeaveParty() && racePauseUi;
    raceVotePanel.visible=(voteOpen || raceExitOpen) && !confirmEnd.visible;
    raceVoteStatus.visible=voteOpen;
    raceCursorHint.visible=voteOpen || raceExitOpen;
    raceCursorHint.text=racePauseUi?"Esc resumes":"Hold Alt for cursor";
    skipRace.visible=voteOpen && !mine.raceSkipVote;
    giveUp.visible=voteOpen && !giveUpQueued;
    giveUp.label=Host::Time()<giveUpArmedUntil?"Confirm Give Up":"Give Up";
    raceLeave.visible=raceExitOpen;
    raceLeave.label=CanEndParty()?"End Party":"Leave Party";
    if (voteOpen) {
        int eligible;
        int votes=RaceSkipVotes(eligible);
        string voteText="Skip race   "+votes+"/"+eligible;
        if (raceVoteStatus.text!=voteText) raceVoteStatus.text=voteText;
        skipRace.visible=!mine.raceSkipVote;
    }
    durationLabel.text="Race duration: "+raceSeconds+" s"+(CanSetDuration()?" (1-"+MAX_RACE_SECONDS+" s)":"");
    durationLabel.visible=phase==MENU;
    durationInput.visible=CanSetDuration(); durationApply.visible=CanSetDuration();
    for (uint i=0;i<3;i++) durationPresets[i].visible=CanSetDuration();
    roundsLabel.text="Multiplayer rounds: "+roundLimit+(CanSetDuration()?" (1-100)":"");
    roundsLabel.visible=phase==MENU;
    roundsInput.visible=CanSetDuration(); roundsApply.visible=CanSetDuration();
    for(uint i=0;i<3;i++) roundsPresets[i].visible=CanSetDuration();
    mapLabel.text="Map: "+MAP_NAMES[mapChoice];
    mapLabel.visible=phase==MENU;
    mapButton.visible=CanSetDuration();
    scaleLabel.text="Object size: "+(scaleUnlimited?"Unlimited":"Limited (90-110%)");
    scaleLabel.visible=phase==MENU;
    scaleButton.visible=CanSetDuration();
    buildLabel.text="Build duration: "+buildSeconds+" s";
    buildLabel.visible=phase==MENU;
    buildInput.visible=CanSetDuration(); buildApply.visible=CanSetDuration();
    for(uint i=0;i<3;i++) buildPresets[i].visible=CanSetDuration();
    string text, rosterText;
    if (phase==MENU) {
        text="Ballest Party Mode";
        if (Together::LobbyState()=="in lobby") text+="   "+players.length()+"/4";
        if (Together::LobbyState()=="in lobby") for(uint i=0;i<players.length();i++) {
            PartyLink@ link=players[i].id==Together::OwnId()?null:Link(players[i].id);
            bool connected=players[i].id==Together::OwnId() || (link !is null && link.version==VERSION && Host::Time()-link.seen<=15);
            if (i>0) rosterText+="\n";
            rosterText+=(i==0?"HOST  ":"PLAYER  ")+players[i].name+(players[i].id==Together::OwnId()?" (you)":"")+(connected?" - ready":" - connecting");
        }
    }
    if (phase==BUILD_LOADING) text=round+"   |   Loading build";
    if (phase==BUILD) text=ownPlaced?"Object locked":"Build";
    if (phase==RACE_LOADING) text=round+"   |   "+(!raceLoaded?"Loading race":mine.ready?"Waiting for Ready":
        "Ready to race?  (auto in "+int(Math::ceil(Max(0.0,READY_AUTO_SECONDS-(now-raceLoadedAt))))+" s)");
    if (phase==RACING) text=round+"   |   "+(!myResult?"Racing":mine.unverified?"Finish unverified":mine.finish<=0?"DNF":"Finished");
    if (phase==REPLAY_LOADING) text=round+"   |   Loading replay";
    if (phase==WATCHING) text=round+(resultHoldAt>=0?"   |   Results":"   |   Replay");
    if (phase==STOPPED) text+="Party ended: "+errorText;
    if (hostEndAt>=0) text="Ending party...";
    if (status.text!=text) status.text=text;
    if (lobbyRoster.text!=rosterText) lobbyRoster.text=rosterText;
    lobbyRoster.visible=rosterText!="";
    bool inMenu=phase==MENU;
    closeMenu.visible=inMenu;
    bool showCreate=inMenu && Together::LobbyState()!="in lobby";
    bool showInvite=inMenu && Hosting(), showCopy=inMenu && Together::LobbyState()=="in lobby";
    bool showStart=inMenu && Hosting(), showLeave=CanLeaveParty() && !showRaceHud;
    if (create.visible!=showCreate) create.visible=showCreate;
    if (invite.visible!=showInvite) invite.visible=showInvite;
    if (copyCode.visible!=showCopy) copyCode.visible=showCopy;
    if (code.visible!=showCreate) code.visible=showCreate;
    if (joinButton.visible!=showCreate) joinButton.visible=showCreate;
    if (start.visible!=showStart) start.visible=showStart;
    if (leave.visible!=showLeave) leave.visible=showLeave;
    leave.label=CanEndParty()?"End Party":"Leave Party";
    closeEnded.visible=phase==STOPPED;
    bool showChoice=phase==BUILD && selected<0 && !ownPlaced && !confirmEnd.visible;
    picker.visible=showChoice;
    if (showChoice) pickerTitle.text=Editor::IsOpen()?"Choose your object":"Return to the editor to choose";
    bool showCommit=phase==BUILD && selected>=0 && !ownPlaced && Editor::IsOpen();
    if (commit.visible!=showCommit) commit.visible=showCommit;
    resetScale.visible=showCommit; scaleDown.visible=showCommit; scaleUp.visible=showCommit;
    readyButton.visible=phase==RACE_LOADING && raceLoaded && !mine.ready;
    showResultsButton.visible=Hosting() && All(2) &&
        (phase==REPLAY_LOADING || (phase==WATCHING && replayPlanned && resultHoldAt<0));
    skipReplay.visible=phase==WATCHING && replayPlanned && resultHoldAt<0;
    nextRound.visible=phase==WATCHING && Hosting() && All(4) && roundNumber<roundLimit;
    buildLegend.visible=showCommit;
    string help;
    if (phase==MENU && !Compatible()) help="2-4 players";
    else if (phase==BUILD && !ownPlaced && !Editor::IsOpen()) help="Return to the editor to place your object";
    else if (phase==RACING && myResult) help="Results are shown after everyone finishes.";
    else if (phase==WATCHING && resultHoldAt<0) {
        int votes=0; for(uint i=0;i<players.length();i++) if(players[i].skip) votes++;
        help="Skip votes  "+votes+"/"+players.length();
    }
    if (phase==MENU && Together::LobbyState()!="none" && Together::LobbyState()!="in lobby")
        help="Connecting: "+Together::LobbyState();
    string waiting=phase==STOPPED?"":WaitingFor();
    if (waiting!="") help+=(help==""?"":"\n")+waiting;
    if (freeCam && (phase==RACE_LOADING || phase==WATCHING)) help+=(help==""?"":"\n")+"Right mouse + W A S D: move the camera   |   Wheel: speed x"+FormatSpeed(camSpeed);
    if (Host::Time()<noticeUntil && phase!=STOPPED) help=notice;
    if (detail.text!=help) detail.text=help;
    detail.visible=help!="";
    result.visible=result.text!="" && phase==WATCHING;
    int wantedLayout=inMenu?0:1;
    if (appliedLayout!=wantedLayout && !inMenu)
    {
        window.movable=false;
        window.SetAnchor(1,0.04f); window.SetPivot(1,0); window.SetOffset(-24,0);
        status.SetWidth(290); detail.SetWidth(290); result.SetWidth(290);
    }
    else if (appliedLayout!=wantedLayout)
    {
        window.SetAnchor(0.5f,0.08f); window.SetPivot(0.5f,0); window.SetOffset(0,0);
        window.movable=true;
        status.SetWidth(0); detail.SetWidth(420); result.SetWidth(420);
    }
    appliedLayout=wantedLayout;
    // The editor and the native pre-race menu supply their own cursors.
    UI::SetCursorVisible(racePanelCursor || confirmEnd.visible ||
        (window.visible && (inMenu || phase==STOPPED || phase==WATCHING ||
        phase==REPLAY_LOADING || (phase==RACING && myResult))));
}
void StylePanel(UI::Window@ panel, float x, float y) {
    panel.SetFont(GAME_FONT,"Regular");
    panel.SetAnchor(x,y); panel.SetPivot(x,y==0.5f?0.5f:0);
    panel.SetBackground(0.019f,0.023f,0.029f,0.94f);
    panel.SetCornerRadius(8); panel.SetPadding(12,9);
}
void Highlight(UI::Button@ button) {
    button.SetBackground(0.75f,1.0f,0.0f,1.0f);
    button.SetTextColor(0.02f,0.025f,0.02f,1.0f);
    button.SetCornerRadius(5);
}
void Main()
{
    CreateBuildPreviewLabels();
    @window=UI::CreateWindow(); StylePanel(window,0.5f,0.08f);
    @status=window.AddText("Ballest Party Mode",19); status.SetColor(0.76f,1.0f,0.12f,1);
    window.AddSpace(0);
    @closeMenu=window.AddButton("X"); closeMenu.SetSize(26,24); closeMenu.SetCornerRadius(5);
    closeMenu.SetTooltip("Close Party Mode"); window.NewRow();
    @lobbyRoster=window.AddText("",14); lobbyRoster.SetWidth(420); lobbyRoster.SetWrap(true); window.NewRow();
    @detail=window.AddText("",13); window.NewRow();
    status.SetWrap(true); detail.SetWrap(true);
    @create=window.AddButton("Host Party"); @invite=window.AddButton("Invite Friend"); @copyCode=window.AddButton("Copy Invite Code"); window.NewRow();
    @scaleLabel=window.AddText("Object size: Limited (90-110%)",17); @scaleButton=window.AddButton("Change Size Mode"); window.NewRow();
    @mapLabel=window.AddText("Map: PROTOTIP",17); @mapButton=window.AddButton("Change Map"); window.NewRow();
    @durationLabel=window.AddText("Race duration: 60 s",17); window.NewRow();
    @durationPresets[0]=window.AddButton("30 s"); @durationPresets[1]=window.AddButton("60 s"); @durationPresets[2]=window.AddButton("90 s");
    @durationInput=window.AddTextInput(100,"Race seconds"); durationInput.clearOnSubmit=false; durationInput.value="60";
    @durationApply=window.AddButton("Apply"); window.NewRow();
    @roundsLabel=window.AddText("Multiplayer rounds: 10",17); window.NewRow();
    @roundsPresets[0]=window.AddButton("5 rounds"); @roundsPresets[1]=window.AddButton("10 rounds"); @roundsPresets[2]=window.AddButton("20 rounds");
    @roundsInput=window.AddTextInput(100,"Rounds"); roundsInput.clearOnSubmit=false; roundsInput.value="10";
    @roundsApply=window.AddButton("Set Rounds"); window.NewRow();
    @buildLabel=window.AddText("Build duration: 60 s",17); window.NewRow();
    @buildPresets[0]=window.AddButton("30 s"); @buildPresets[1]=window.AddButton("60 s"); @buildPresets[2]=window.AddButton("120 s");
    @buildInput=window.AddTextInput(100,"Build seconds"); buildInput.clearOnSubmit=false; buildInput.value="60";
    @buildApply=window.AddButton("Set Build Time"); window.NewRow();
    @code=window.AddTextInput(250,"BPM1: invite code"); code.clearOnSubmit=false; @joinButton=window.AddButton("Join Party"); window.NewRow();
    @start=window.AddButton("Start"); @leave=window.AddButton("End Party");
    @closeEnded=window.AddButton("Close"); window.NewRow();
    @buildLegend=window.AddText("W Move    E Rotate    R Scale",13); window.NewRow();
    @commit=window.AddButton("Lock in object"); @scaleDown=window.AddButton("Size -5%"); @resetScale=window.AddButton("Reset scale"); @scaleUp=window.AddButton("Size +5%"); @readyButton=window.AddButton("Ready"); @skipReplay=window.AddButton("Vote to Skip Replay"); @showResultsButton=window.AddButton("Show results"); @nextRound=window.AddButton("Next Round"); window.NewRow(); @result=window.AddText("",16); result.SetWrap(true);
    Highlight(start); Highlight(commit); Highlight(readyButton);
    @menu=UI::AddMenuButton("ballest party mode"); @footer=UI::AddFooterButton("party mode"); window.visible=false;
    @timerHud=UI::CreateWindow(); StylePanel(timerHud,0.5f,0.095f);
    timerHud.SetBackground(0.019f,0.023f,0.029f,0.82f); timerHud.SetPadding(10,5); timerHud.SetBlocksClicks(false);
    @remainingText=timerHud.AddText("",16); timerHud.visible=false;
    @raceVotePanel=UI::CreateWindow(); StylePanel(raceVotePanel,1,0.04f);
    raceVotePanel.SetOffset(-24,0); raceVotePanel.zOrder=145;
    @raceVoteStatus=raceVotePanel.AddText("Skip race",16); raceVotePanel.NewRow();
    @skipRace=raceVotePanel.AddButton("Vote to Skip Race"); Highlight(skipRace);
    @giveUp=raceVotePanel.AddButton("Give Up"); giveUp.SetTooltip("End your run now as a DNF");
    @raceLeave=raceVotePanel.AddButton("Leave Party"); raceLeave.visible=false;
    raceVotePanel.NewRow(); @raceCursorHint=raceVotePanel.AddText("Hold Alt for cursor",12);
    raceVotePanel.visible=false;
    @picker=UI::CreateWindow(); StylePanel(picker,0.5f,0.5f); picker.SetPadding(18,14); picker.SetRowGap(10); picker.zOrder=145;
    const float previewWidth=196, labelWidth=206, gap=12;
    @pickerTitle=picker.AddText("Choose your object",24); pickerTitle.SetWidth(3*labelWidth+2*gap); pickerTitle.SetAlign(1);
    picker.NewRow();
    for (uint i=0;i<3;i++) {
        @choicePreviews[i]=picker.AddIconButton("");
        choicePreviews[i].SetSize(previewWidth,256); choicePreviews[i].SetCornerRadius(6);
        choicePreviews[i].SetBackground(0.095f,0.115f,0.14f,1);
        if (i>0) choicePreviews[i].SetGapBefore(gap);
    }
    picker.NewRow();
    for (uint i=0;i<3;i++) {
        @choiceLabels[i]=picker.AddText("",16);
        choiceLabels[i].SetWidth(labelWidth); choiceLabels[i].SetAlign(1); choiceLabels[i].SetWrap(true);
        choiceLabels[i].SetColor(0.76f,1.0f,0.12f,1);
        if (i>0) choiceLabels[i].SetGapBefore(gap);
    }
    picker.visible=false;
    @confirmEnd=UI::CreateWindow(); StylePanel(confirmEnd,0.5f,0.5f); confirmEnd.zOrder=180;
    @confirmQuestion=confirmEnd.AddText("End this party?",21); confirmEnd.NewRow();
    @cancelLeave=confirmEnd.AddButton("Cancel"); Highlight(cancelLeave);
    @confirmLeave=confirmEnd.AddButton("End Party");
    confirmEnd.visible=false;
    CreatePodium();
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
    UpdateExitRoute();
    UpdateFreeCam(dt);
    if (phase==PARTY_DONE) { UpdatePodium(); return; }
    if (hostEndAt>=0) {
        if (Host::Time()>=hostEndAt) ReturnToMenu();
        return;
    }
    if (phase==RACING && Me() !is null && !Me().terminal) {
        bool cursor=Input::Down(Input::Alt);
        // Ballest's race menu can open without pausing the game world. Read
        // its cursor only when this panel has released its own request.
        bool paused=Race::IsPaused() || ((cursor || racePanelCursor || confirmEnd.visible)
            ?racePauseUi:UI::CursorShown());
        if (paused!=racePauseUi || cursor!=racePanelCursor) {
            racePauseUi=paused;
            racePanelCursor=cursor;
            // Hide the native Restart/Improve controls until the pause closes.
            Hud::HideGame(paused);
            Refresh();
        }
    } else if (racePanelCursor || racePauseUi) {
        racePanelCursor=false;
        racePauseUi=false;
        Refresh();
    }
    bool loading=phase==BUILD_LOADING || phase==RACE_LOADING;
    // Require the main menu for a moment so a one-frame flicker during a map change cannot end the party.
    bool atMainMenu=sessionActive && !loading && UI::MainMenuShown() && !Race::OnTrack();
    if (!atMainMenu) exitSeenAt=-1;
    else if (exitSeenAt<0) exitSeenAt=Host::Time();
    if (atMainMenu && Host::Time()-exitSeenAt>=1.0)
    {
        exitSeenAt=-1;
        if (CanEndParty()) AnnouncePartyEnd();
        else ReturnToMenu(false);
        Log::Info("PARTY HF2 native Exit ended the party");
        return;
    }
    if ((menu.Clicked() || footer.Clicked()) && !confirmEnd.visible && (phase!=RACING || Me() is null || Me().terminal)) window.visible=!window.visible;
    if (closeMenu.Clicked() && phase==MENU && window.visible && !confirmEnd.visible)
    {
        window.visible=false;
        Refresh();
    }
    if (CanSetDuration())
    {
        if (mapButton.Clicked()) NextMap();
        if (scaleButton.Clicked()) ToggleScaleMode();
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
    if (giveUp.Clicked() && CanVoteSkipRace() && !giveUpQueued)
    {
        // Two clicks so a stray click cannot end the run.
        if (Host::Time()<giveUpArmedUntil) { giveUpQueued=true; giveUpArmedUntil=-1; }
        else giveUpArmedUntil=Host::Time()+3;
        lastUi=-100;
    }
    if (skipRace.Clicked() && CanVoteSkipRace() && !Me().raceSkipVote)
    {
        Me().raceSkipVote=true;
        Enqueue("RACE_SKIP_VOTE|"+session+"|"+roundNumber);
        lastUi=-100;
    }
    if (confirmEnd.visible && !CanLeaveParty())
    {
        confirmEnd.visible=false; window.visible=true; lastUi=-100;
    }
    if ((leave.Clicked() || raceLeave.Clicked()) && CanLeaveParty() && !confirmEnd.visible)
    {
        bool host=CanEndParty();
        confirmQuestion.text=host?"End this party?":"Leave this party?";
        confirmLeave.label=host?"End Party":"Leave Party";
        confirmEnd.visible=true; window.visible=false; picker.visible=false; lastUi=-100;
    }
    if (confirmEnd.visible && cancelLeave.Clicked())
    {
        confirmEnd.visible=false; window.visible=true; lastUi=-100;
    }
    if (confirmEnd.visible && confirmLeave.Clicked() && CanLeaveParty())
    {
        if (CanEndParty()) AnnouncePartyEnd();
        else ReturnToMenu();
        return;
    }
    if (phase==STOPPED && closeEnded.Clicked())
    {
        ReturnToMenu();
        return;
    }
    GroupUpdate();
}
void OnDisabled() { UI::SetCursorVisible(false); CloseCourse(sessionActive,false); exitFile=RemoveMap(exitFile); Together::LeaveLobby(); }
