class PartyScore {
    int wins=0, finishes=0, dnf=0, unverified=0, milliseconds=0;
    int Average() const { return finishes==0 ? 0 : (milliseconds+finishes/2)/finishes; }
}

array<PartyScore@> partyScores;
UI::Window@ podium;
UI::Button@ exitToMenu;
UI::Text@ finalHeading;
array<UI::Text@> podiumNames(3), podiumPlaces(3), standings(4);
array<UI::Rect@> podiumSteps(3);
bool exitRequested=false;

void ResetStandings() {
    partyScores.resize(0);
    for (uint i=0;i<players.length();i++) partyScores.insertLast(PartyScore());
}

void ScoreRound() {
    double best=MAX_RACE_SECONDS+1;
    for (uint i=0;i<players.length();i++) {
        Participant@ p=players[i];
        if (!p.departed && !p.unverified && p.finish>0 && p.finish<best) best=p.finish;
    }
    for (uint i=0;i<players.length();i++) {
        Participant@ p=players[i];
        PartyScore@ score=partyScores[i];
        if (p.departed) continue;
        if (p.unverified) score.unverified++;
        else if (p.finish<=0) score.dnf++;
        else {
            score.finishes++;
            score.milliseconds+=int(Math::floor(p.finish*1000+0.5));
            if (p.finish-best<0.0005) score.wins++;
        }
    }
}

string EncodeStandings() {
    string packet;
    for (uint i=0;i<partyScores.length();i++) {
        PartyScore@ s=partyScores[i];
        packet+="|"+s.wins+","+s.finishes+","+s.dnf+","+s.unverified+","+s.milliseconds;
    }
    return packet;
}

bool DecodeStandings(array<string>@ packet) {
    if (packet.length()!=players.length()+4) return false;
    array<PartyScore@> scores;
    for (uint i=4;i<packet.length();i++) {
        array<string>@ fields=packet[i].split(",");
        if (fields.length()!=5) return false;
        array<int> values;
        for (uint j=0;j<fields.length();j++) {
            if (fields[j]=="" || fields[j].length()>8 || fields[j].findFirstNotOf("0123456789")>=0) return false;
            values.insertLast(int(parseInt(fields[j])));
        }
        PartyScore@ s=PartyScore();
        s.wins=values[0]; s.finishes=values[1]; s.dnf=values[2]; s.unverified=values[3]; s.milliseconds=values[4];
        if (s.wins>s.finishes || s.finishes+s.dnf+s.unverified>roundLimit ||
            s.milliseconds>s.finishes*raceSeconds*1000+s.finishes) return false;
        scores.insertLast(s);
    }
    partyScores=scores;
    return true;
}

// Ranking: most round wins first. Equal wins are split by the average time of the
// rounds a player finished (DNF rounds do not count toward it), then by fewer DNFs.
// Players who left the party are listed last.
bool ScoresAhead(int a,int b) {
    if (players[a].departed!=players[b].departed) return !players[a].departed;
    PartyScore@ first=partyScores[a];
    PartyScore@ second=partyScores[b];
    if (first.wins!=second.wins) return first.wins>second.wins;
    if ((first.finishes>0)!=(second.finishes>0)) return first.finishes>0;
    if (first.finishes>0 && first.Average()!=second.Average()) return first.Average()<second.Average();
    return first.finishes>second.finishes;
}

void CreatePodium() {
    @podium=UI::CreateWindow(); StylePanel(podium,1,0.06f);
    podium.SetOffset(-20,0); podium.SetRowGap(6); podium.zOrder=145;
    @finalHeading=podium.AddText("Final standings",22);
    finalHeading.SetWidth(384); finalHeading.SetColor(0.76f,1,0.12f,1);
    podium.NewRow();
    podium.AddText("Winner: most rounds won   |   Ties: best average time",13);
    podium.NewRow();
    // Reserve room in the native window's rows for the overlaid podium blocks.
    podium.AddText(" \n \n \n \n \n \n ",15);
    array<int> heights={42,58,32};
    for (uint i=0;i<3;i++) {
        float x=float(i)*128+4, top=178-float(heights[i]);
        @podiumSteps[i]=podium.AddRect(x,top,120,float(heights[i]));
        @podiumNames[i]=podium.AddTextAt("",13,x,top-18);
        @podiumPlaces[i]=podium.AddTextAt("",17,x,top+8);
        podiumNames[i].SetWidth(120); podiumNames[i].SetAlign(1);
        podiumPlaces[i].SetWidth(120); podiumPlaces[i].SetAlign(1);
    }
    podiumSteps[0].SetColor(0.29f,0.36f,0.43f,1);
    podiumSteps[1].SetColor(0.30f,0.42f,0.07f,1);
    podiumSteps[2].SetColor(0.40f,0.26f,0.17f,1);
    podium.NewRow();
    for (uint i=0;i<standings.length();i++) {
        @standings[i]=podium.AddText("",14);
        standings[i].SetWidth(384); standings[i].SetWrap(true);
        podium.NewRow();
    }
    @exitToMenu=podium.AddButton("Exit to Menu"); Highlight(exitToMenu);
    podium.visible=false;
}

// Podium blocks are narrow; long Steam names are shortened there (the table shows them in full).
string PodiumName(const string &in name) {
    if (name.length()<=13) return name;
    uint cut=12;
    while (cut>0 && (name[cut]&0xC0)==0x80) cut--;   // never split a UTF-8 letter such as č
    return name.substr(0,cut)+"..";
}

void PresentStandings() {
    array<int> order, ranks;
    for (uint i=0;i<partyScores.length();i++) {
        uint at=order.length();
        while (at>0 && ScoresAhead(int(i),order[at-1])) at--;
        order.insertAt(at,int(i));
    }
    bool hasFinisher=order.length()>0 && !players[order[0]].departed && partyScores[order[0]].finishes>0;
    finalHeading.text=hasFinisher?"Final standings":"Final standings - no finishers";
    for (uint i=0;i<order.length();i++) {
        int slot=order[i];
        PartyScore@ score=partyScores[slot];
        int rank=i==0 || ScoresAhead(order[i-1],slot)?int(i)+1:ranks[i-1];
        ranks.insertLast(rank);
        string average=score.finishes==0?"no finish":formatFloat(score.Average()/1000.0,"",0,3)+" s over "+score.finishes+(score.finishes==1?" round":" rounds");
        string place=players[slot].departed?"-":"#"+rank;
        standings[i].text=place+"  "+players[slot].name+(players[slot].departed?" (left)":"")+
            "   |   "+score.wins+(score.wins==1?" win":" wins")+"   |   Avg "+average+
            "   |   "+score.dnf+" DNF"+(score.unverified>0?"   |   "+score.unverified+" unverified":"");
        standings[i].visible=true;
    }
    for (uint i=order.length();i<standings.length();i++) standings[i].visible=false;
    array<uint> podiumOrder={1,0,2};
    for (uint i=0;i<3;i++) {
        uint j=podiumOrder[i];
        bool show=j<order.length() && !players[order[j]].departed && partyScores[order[j]].finishes>0;
        podiumSteps[i].visible=show;
        podiumNames[i].visible=show;
        podiumPlaces[i].visible=show;
        if (!show) continue;
        podiumNames[i].text=PodiumName(players[order[j]].name);
        podiumPlaces[i].text="#"+ranks[j];
    }
    exitRequested=false;
    podium.visible=true;
    UI::SetCursorVisible(true);
}

void UpdatePodium() {
    if (Together::LobbyState()=="in lobby" && Together::LobbyId()==lobbyId && Together::LobbyOwnerId()==ownerId) {
        if (Hosting()) SyncParticipants();
        ReceiveTransport();
        PumpTransport();
    }
    if (exitToMenu.Clicked()) exitRequested=true;
    // Give the final standings time to reach every guest before the host leaves.
    if (exitRequested && (!Hosting() || TransportIdle() || Host::Time()-phaseSince>=20)) LeavePodium();
    else if (UI::MainMenuShown() && !Race::OnTrack()) ReturnToMenu(false);
}

// ReturnToMenu calls Together::Leave, which ends an editor session but leaves a race opened with
// Tracks::OpenLocal loaded. So after closing the party, open the game's pause menu, whose Exit
// returns to the main menu.
void LeavePodium() {
    bool onCourse=Race::OnTrack();
    ReturnToMenu();
    if (!onCourse || !Race::OnTrack()) return;
    if (Race::IsPaused() || Race::SetPaused(true)) return;
    window.visible=true;
    Notice("Press Esc and choose Exit to return to the main menu.");
    Log::Warn("PARTY could not open the pause menu after the final standings");
}
