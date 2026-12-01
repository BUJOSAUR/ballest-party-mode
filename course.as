// Party Mode only writes its own temporary copies of the bundled course.
class Offer {
    string name, icon, classPath, beforeTransform, afterTransform;
    double radius;
}

array<Offer@> catalogue;
array<int> offers;
array<string> additions;
array<int> fixedPieces;
string baseBeforeItems, baseAfterItems, buildFile, raceFile;
string expectedRaceKey;
double startX, startY, startZ, finishX, finishY, finishZ;
int pieceId=-1, openingMap=-1;
array<double> draftTransform;
int basePieceCount=0;

// Return the close of a JSON object/array, ignoring brackets in quoted strings.
int ClosingBracket(const string &in json, int start) {
    bool quoted=false;
    int depth=0;
    for (uint i=uint(start); i<json.length(); i++) {
        uint8 c=json[i];
        if (quoted) {
            if (c==92) i++;
            else if (c==34) quoted=false;
        } else if (c==34) quoted=true;
        else if (c==91 || c==123) depth++;
        else if ((c==93 || c==125) && --depth==0) return int(i);
    }
    return -1;
}

bool LoadCourse() {
    string base=Plugins::ReadFile("maps/party_base.balledit");
    basePieceCount=Json::Count(base,"items");
    int key=base.findFirst("\"items\"");
    int open=key<0?-1:base.findFirst("[",key);
    int close=open<0?-1:ClosingBracket(base,open);
    if (close<0 || basePieceCount<2 || Json::Number(base,"worldSettings.levelData.levelPublishedFileId",1)>0) return false;
    baseBeforeItems=base.substr(0,close);
    baseAfterItems=base.substr(close);
    int starts=0, finishes=0;
    for (int i=0; i<basePieceCount; i++) {
        string path="items."+i;
        string cls=Json::String(base,path+".actorToSpawn");
        path+=".itemTransform.translation";
        if (cls.findFirst("/PlayerStart/MP_PlayerStart.")>=0) {
            starts++;
            startX=Json::Number(base,path+".x");
            startY=Json::Number(base,path+".y");
            startZ=Json::Number(base,path+".z");
        } else if (cls.findFirst("/MapTriggers/BP_Checkpoint.")>=0) {
            finishes++;
            finishX=Json::Number(base,path+".x");
            finishY=Json::Number(base,path+".y");
            finishZ=Json::Number(base,path+".z");
        }
    }
    additions.resize(0);
    return starts==1 && finishes==1;
}

bool LoadCatalogue() {
    if (catalogue.length()>=3) return true;
    array<Offer@> entries;
    array<string>@ rows=Plugins::ReadFile("maps/object-catalogue.txt").split("\n");
    for (uint i=0; i<rows.length(); i++) {
        if (rows[i]=="" || rows[i][0]==35) continue;
        // The last field is a native map item with default object properties.
        int a=rows[i].findFirst("|"), b=a<0?-1:rows[i].findFirst("|",a+1);
        int c=b<0?-1:rows[i].findFirst("|",b+1);
        if (c<0) return false;
        Offer@ offer=Offer();
        offer.name=rows[i].substr(0,a);
        offer.icon=rows[i].substr(a+1,b-a-1);
        offer.radius=parseFloat(rows[i].substr(b+1,c-b-1));
        string item=rows[i].substr(c+1);
        string cls=Json::String(item,"actorToSpawn");
        int first=cls.findFirst("'"), last=cls.findLast("'");
        if (first<0 || last<=first || offer.radius<=0 || offer.radius>100000) return false;
        offer.classPath=cls.substr(first+1,last-first-1);
        int key=item.findFirst("\"itemTransform\"");
        int open=key<0?-1:item.findFirst("{",key);
        int close=open<0?-1:ClosingBracket(item,open);
        if (close<0) return false;
        offer.beforeTransform=item.substr(0,open);
        offer.afterTransform=item.substr(close+1);
        entries.insertLast(offer);
    }
    if (entries.length()<3) return false;
    catalogue=entries;
    return true;
}

string MapSnapshot() {
    return baseBeforeItems+(additions.length()>0?","+join(additions,","):"")+baseAfterItems;
}

string RemoveMap(const string &in file) {
    if (file=="" || Tracks::RemoveTemporaryMap(file)) return "";
    Log::Warn("Party Mode could not remove a temporary map.");
    return file;
}

void ClearPresentation() {
    Replay::StopGhosts();
    Camera::Release();
    Race::HideBall(false);
    Hud::HideGame(false);
    Hud::HideEditor(false);
}

void CloseCourse(bool toMenu) {
    ClearPresentation();
    ClearRunSamples();
    Race::ContinuousRespawn(false);
    if (toMenu && !UI::MainMenuShown()) Together::Leave();
    buildFile=RemoveMap(buildFile);
    raceFile=RemoveMap(raceFile);
    additions.resize(0);
}

bool OpenBuild() {
    ClearPresentation();
    Race::ContinuousRespawn(false);
    buildFile=Tracks::CreateTemporaryMap(session+"-build-"+roundNumber,MapSnapshot());
    if (buildFile=="") return false;
    array<string>@ paths=Together::SavedMaps();
    openingMap=Host::MapNumber();
    Together::HostNextEditor(false);
    pieceId=-1;
    fixedPieces.resize(0);
    for (uint i=0; i<paths.length(); i++) {
        string path=paths[i];
        if (path.length()>buildFile.length() && path.substr(path.length()-buildFile.length())==buildFile)
            return Together::OpenMap(path);
    }
    return false;
}

bool OpenRoundRace() {
    string snapshot=MapSnapshot();
    mapHash=Data::Digest(snapshot);
    raceFile=Tracks::CreateTemporaryMap(session+"-race-"+roundNumber,snapshot);
    if (raceFile=="" || !Tracks::OpenLocal(raceFile)) return false;
    string mapPrefix="Map_LevelEditorMain&";
    string mapSuffix=".balledit";
    expectedRaceKey="custom:local:"+raceFile.substr(mapPrefix.length(),raceFile.length()-mapPrefix.length()-mapSuffix.length());
    Hud::HideEditor(false);
    Hud::HideGame(true);
    Phase(RACE_LOADING);
    return true;
}

void SelectOffers() {
    offers.resize(0);
    string seed=Data::Digest(session+"|"+roundNumber+"|"+Together::OwnId());
    array<int> pool;
    for (uint i=0; i<catalogue.length(); i++) pool.insertLast(int(i));
    string labels="";
    for (uint i=0; i<3; i++) {
        uint pick=uint(parseUInt(seed.substr(i*8,8),16)) % pool.length();
        offers.insertLast(pool[pick]);
        pool.removeAt(pick);
        Offer@ offer=catalogue[offers[i]];
        choices[i].label=offer.name;
        choiceIcons[i].path=offer.icon;
        labels+=(i==0?"":"|")+offer.name;
    }
    Log::Info("PARTY offers="+labels);
}

int SpawnOffer(int index, const array<double> &in transform) {
    array<string> classes={catalogue[index].classPath};
    array<int>@ made=Editor::SpawnPieces(classes,transform,false);
    return made.length()==1 ? made[0] : -1;
}

bool ChooseOffer(int choice) {
    if (choice<0 || choice>=int(offers.length()) || selected>=0) return false;
    // Separate initial locations by roster order so untouched choices do not overlap.
    double y=startY-715.0-350.0*Index(Together::OwnId());
    array<double> transform={startX+455,y,startZ+32,0,0,0,1,1,1};
    pieceId=SpawnOffer(offers[choice],transform);
    if (pieceId<0) return false;
    selected=choice;
    draftTransform=transform;
    return true;
}

bool ReadOfferTransform(array<double> &out v) {
    v.resize(9);
    return pieceId>=0 && Editor::GetLocation(pieceId,v[0],v[1],v[2]) &&
        Editor::GetRotation(pieceId,v[3],v[4],v[5]) && Editor::GetScale(pieceId,v[6],v[7],v[8]);
}

bool ClampOfferScale(array<double> &inout v) {
    bool changed=false;
    for (uint i=6; i<9; i++) {
        double value=v[i];
        if (!(value>=0.9 && value<=1.1)) {
            v[i]=value<0.9?0.9:value>1.1?1.1:1.0;
            changed=true;
        }
    }
    return changed;
}

bool ResetOfferScale() {
    array<double> v;
    if (selected<0 || !ReadOfferTransform(v)) return false;
    v[6]=v[7]=v[8]=1.0;
    array<int> old={pieceId};
    array<string> classes={catalogue[offers[selected]].classPath};
    array<int>@ made=Editor::ReplacePieces(old,classes,v,false);
    if (made.length()!=1) return false;
    pieceId=made[0];
    draftTransform=v;
    return true;
}

bool ValidTransform(int index, const array<double> &in v) {
    if (index<0 || index>=int(catalogue.length()) || v.length()!=9) return false;
    for (uint i=0; i<v.length(); i++) {
        double limit=i<3?1000000.0:i<6?3600.0:1.100001;
        if (!(v[i]>=-limit && v[i]<=limit)) return false;
    }
    if (v[6]<0.899999 || v[7]<0.899999 || v[8]<0.899999) return false;
    double x=v[0]-finishX, y=v[1]-finishY, z=v[2]-finishZ;
    double clearance=500+catalogue[index].radius*Max(v[6],Max(v[7],v[8]));
    return x*x+y*y+z*z>=clearance*clearance;
}

string CaptureOffer() {
    array<int>@ current=Editor::Pieces();
    if (current.length()!=fixedPieces.length()+1) return "";
    for (uint i=0; i<fixedPieces.length(); i++) if (current.find(fixedPieces[i])<0) return "";
    array<double> v;
    if (!ReadOfferTransform(v)) return "";
    bool clamped=ClampOfferScale(v);
    if (!ValidTransform(offers[selected],v)) return "";
    string packet=""+offers[selected];
    for (uint i=0; i<v.length(); i++) packet+="|"+formatFloat(v[i],"",0,6);
    if (clamped) {
        Notice("Object locked. Its scale was adjusted to 90-110% for the shared map.");
        Log::Info("PARTY placement scale clamped");
    }
    return packet;
}

bool DecodePlacement(const string &in packet, int &out index, array<double> &out v) {
    array<string>@ parts=packet.split("|");
    if (parts.length()!=10) return false;
    uint read=0;
    index=int(parseInt(parts[0],10,read));
    if (read==0 || read!=parts[0].length()) return false;
    v.resize(9);
    for (uint i=0; i<9; i++) {
        v[i]=parseFloat(parts[i+1],read);
        if (read==0 || read!=parts[i+1].length()) return false;
    }
    return ValidTransform(index,v);
}

string XYZ(double x,double y,double z) {
    return "{\"x\":"+formatFloat(x,"",0,10)+",\"y\":"+formatFloat(y,"",0,10)+",\"z\":"+formatFloat(z,"",0,10);
}

string MapItem(const string &in packet) {
    int index;
    array<double> v;
    if (!DecodePlacement(packet,index,v)) return "";
    // Unreal rotator (pitch, yaw, roll) to its serialized FQuat.
    double halfDegrees=0.008726646259971648;
    double p=v[3]*halfDegrees, y=v[4]*halfDegrees, r=v[5]*halfDegrees;
    double sp=Math::sin(p), cp=Math::cos(p), sy=Math::sin(y), cy=Math::cos(y);
    double sr=Math::sin(r), cr=Math::cos(r);
    return catalogue[index].beforeTransform+"{\"rotation\":"+
        XYZ(cr*sp*sy-sr*cp*cy,-cr*sp*cy-sr*cp*sy,cr*cp*sy-sr*sp*cy)+
        ",\"w\":"+formatFloat(cr*cp*cy+sr*sp*sy,"",0,10)+"},\"translation\":"+
        XYZ(v[0],v[1],v[2])+"},\"scale3D\":"+XYZ(v[6],v[7],v[8])+"}}"+catalogue[index].afterTransform;
}

void ShowPlayback() {
    Hud::HideGame(true);
    Race::HideBall(true);
    if (Camera::Take()) {
        double x=(startX+finishX)*0.5, y=(startY+finishY)*0.5, z=(startZ+finishZ)*0.5+180;
        double dx=finishX-startX, dy=finishY-startY;
        double distance=Max(2500,Math::sqrt(dx*dx+dy*dy)*0.8);
        Camera::Set(x-distance*0.22,y-distance*0.62,z+distance*0.42,-33,70,68);
    }
    window.visible=true;
}
