// Drafts are disposable visual hints. The reliable placement stream owns the course.
array<UI::Window@> draftLabels(4);
array<UI::Text@> draftNames(4);
const array<float> draftColors={0.28f,0.83f,1.0f, 1.0f,0.63f,0.25f, 0.76f,0.50f,1.0f, 0.61f,0.92f,0.40f};
int draftSequence=0;
double draftAttempt=-100, draftSent=-100;
string lastDraft;
int finishOutline=0, startOutline=0;
// Box around your own object, shown in build only when the precise shape check is unavailable.
int ownOutline=0;
array<double> ownOutlineScale;

void CreateBuildPreviewLabels() {
    for (uint i=0;i<draftLabels.length();i++) {
        @draftLabels[i]=UI::CreateWindow();
        StylePanel(draftLabels[i],0,0);
        draftLabels[i].SetPadding(5,2);
        draftLabels[i].SetBlocksClicks(false);
        draftLabels[i].visible=false;
        @draftNames[i]=draftLabels[i].AddText("",13);
        draftNames[i].SetColor(draftColors[3*i],draftColors[3*i+1],draftColors[3*i+2],1);
    }
}

void ResetDraftBroadcast() {
    draftSequence=0;
    draftAttempt=-100;
    draftSent=-100;
    lastDraft="";
}

void BroadcastDraft(double now) {
    if (phase!=BUILD || ownPlaced || selected<0 || now-draftAttempt<0.25 || !TransportIdle() ||
        !Editor::IsOpen() || Editor::IsTesting()) return;
    for (uint i=0;i<links.length();i++) if (links[i].pendingAck!=0) return;
    draftAttempt=now;
    array<double> transform;
    if (!ReadOfferTransform(transform)) return;
    // Keep movement packets small and avoid sending tiny gizmo jitter.
    int item=offers[selected];
    if (!ValidTransform(item,transform)) return;
    string packet=""+item;
    for (uint i=0;i<9;i++) packet+="|"+formatFloat(transform[i],"",0,i<6?1:3);
    if (packet==lastDraft && now-draftSent<1.0) return;
    if (Together::SendPluginMessage("V7|"+session+"|"+roundNumber+"|"+(draftSequence+1)+"|"+packet)) {
        draftSequence++;
        lastDraft=packet;
        draftSent=now;
    }
}

void ReceiveDraft(const string &in from,const string &in message,const array<string>@ fields) {
    if (!sessionActive || phase!=BUILD || fields.length()!=14 || fields[1]!=session || fields[2]!=""+roundNumber ||
        fields[3].length()==0 || fields[3].length()>8 || fields[3].findFirstNotOf("0123456789")>=0) return;
    int at=Index(from);
    if (at<0) return;
    Participant@ player=players[at];
    int sequence=int(parseInt(fields[3]));
    if (player.placed || sequence<=player.draftSequence) return;
    int start=int(fields[0].length()+fields[1].length()+fields[2].length()+fields[3].length())+4;
    string packet=message.substr(start);
    if (packet==player.draftPacket) {
        player.draftSequence=sequence;
        player.draftSeen=Host::Time();
        return;
    }
    int item;
    array<double> transform;
    if (!DecodePlacement(packet,item,transform)) return;
    if (player.draftObject!=item) {
        draftNames[at].text=player.name;
        player.draftObject=item;
    }
    player.draftSequence=sequence;
    player.draftSeen=Host::Time();
    player.draftTransform=transform;
    player.draftPacket=packet;
    player.draftDirty=true;
}

void ClearBuildPreview(int at) {
    Participant@ player=players[at];
    if (player.draftShape!=0) Draw::Remove(player.draftShape);
    player.draftShape=0;
    player.draftObject=-1;
    player.draftPacket="";
    player.draftTransform.resize(0);
    player.draftSize.resize(0);
    draftLabels[at].visible=false;
}

void ClearBuildPreviews() {
    for (uint i=0;i<players.length();i++) ClearBuildPreview(int(i));
    if (finishOutline!=0) Draw::Remove(finishOutline);
    finishOutline=0;
    if (startOutline!=0) Draw::Remove(startOutline);
    startOutline=0;
    ClearOwnOutline();
}

void ClearOwnOutline() {
    if (ownOutline!=0) Draw::Remove(ownOutline);
    ownOutline=0;
    ownOutlineScale.resize(0);
}

void UpdateOwnOutline(bool editorActive) {
    array<double> v;
    bool show=editorActive && !sweepsSeePieces && !probePending && !ownPlaced && selected>=0 &&
        ReadOfferTransform(v);
    if (!show) { if (ownOutline!=0) Draw::Show(ownOutline,false); return; }
    bool rescaled=ownOutlineScale.length()!=3;
    if (!rescaled) for (uint i=0;i<3;i++) if (Math::abs(ownOutlineScale[i]-v[6+i])>0.0005) rescaled=true;
    if (ownOutline==0 || rescaled) {
        if (ownOutline!=0) Draw::Remove(ownOutline);
        array<double>@ b=catalogue[offers[selected]].bounds;
        array<double> half={b[3]*Math::abs(v[6]),b[4]*Math::abs(v[7]),b[5]*Math::abs(v[8])};
        array<double> lines=BoxLines(half);
        for (uint i=0;i<lines.length();i++) lines[i]+=b[i%3]*v[6+i%3];
        ownOutline=Draw::Segments(lines,2,1.0f,1.0f,1.0f,false,0.75f);
        ownOutlineScale={v[6],v[7],v[8]};
    }
    if (ownOutline==0) return;
    Draw::Move(ownOutline,v[0],v[1],v[2]);
    Draw::Turn(ownOutline,v[3],v[4],v[5]);
    Draw::Show(ownOutline,true);
}

array<double> BoxLines(const array<double> &in size) {
    array<uint> edges={0,1, 0,2, 0,4, 1,3, 1,5, 2,3, 2,6, 3,7, 4,5, 4,6, 5,7, 6,7};
    array<double> segments;
    for (uint i=0;i<edges.length();i++) {
        for (uint axis=0;axis<3;axis++) segments.insertLast((edges[i] & (1<<axis))!=0?size[axis]:-size[axis]);
    }
    return segments;
}

void UpdateBuildPreviews(double now,bool editorActive) {
    if (editorActive && finishOutline==0) {
        finishOutline=Draw::Segments(BoxLines(finishHalf),2,1.0f,0.65f,0.12f,false,0.65f);
        if (finishOutline!=0) Draw::Move(finishOutline,finishX,finishY,finishZ);
    }
    if (finishOutline!=0) Draw::Show(finishOutline,editorActive);
    if (editorActive && startOutline==0) {
        startOutline=Draw::Segments(BoxLines(startHalf),2,0.2f,0.9f,0.35f,false,0.65f);
        if (startOutline!=0) Draw::Move(startOutline,startX,startY,startZ);
    }
    if (startOutline!=0) Draw::Show(startOutline,editorActive);
    UpdateOwnOutline(editorActive);
    float width=0,height=0;
    bool screen=editorActive && UI::ScreenSize(width,height);
    for (uint i=0;i<players.length();i++) {
        Participant@ player=players[i];
        if (player.draftObject<0) continue;
        if (player.placed || now-player.draftSeen>2.5) {ClearBuildPreview(int(i));continue;}
        if (!editorActive) {
            if (player.draftShape!=0) {Draw::Remove(player.draftShape);player.draftShape=0;}
            draftLabels[i].visible=false;
            continue;
        }
        array<double>@ v=player.draftTransform;
        double radius=catalogue[player.draftObject].radius;
        array<double> size={Max(8,radius*Math::abs(v[6])),Max(8,radius*Math::abs(v[7])),Max(8,radius*Math::abs(v[8]))};
        bool resized=player.draftSize.length()!=3;
        if (!resized) for (uint axis=0;axis<3;axis++) if (size[axis]!=player.draftSize[axis]) resized=true;
        bool rebuilt=player.draftShape==0 || resized;
        if (rebuilt) {
            if (player.draftShape!=0) Draw::Remove(player.draftShape);
            player.draftShape=Draw::Segments(BoxLines(size),3,draftColors[3*i],draftColors[3*i+1],draftColors[3*i+2],false,0.8f);
            player.draftSize=size;
        }
        if (player.draftShape!=0 && (player.draftDirty || rebuilt)) {
            Draw::Move(player.draftShape,v[0],v[1],v[2]);
            Draw::Turn(player.draftShape,v[3],v[4],v[5]);
            player.draftDirty=false;
        }
        float x=0,y=0;
        bool visible=screen && player.draftShape!=0 && Camera::Project(v[0],v[1],v[2]+size[2]+35,x,y) &&
            x>=0 && x<width && y>=0 && y<height;
        if (visible) {
            float left=float(Max(double(x)-105,0)), right=float(Max(double(width)-210,0));
            draftLabels[i].SetRect(left<right?left:right,y-21,210,24);
        }
        draftLabels[i].visible=visible;
    }
}
