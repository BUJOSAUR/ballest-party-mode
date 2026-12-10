// Party Mode only writes its own temporary copies of the bundled course.
class Offer {
    string name, icon, classPath, beforeTransform, afterTransform;
    double radius;
    array<double> bounds;
    array<string> colorableMaterials;
}

const array<string> playerSmoothColors={"Red","Blue","Lime","Yellow"};

bool IsColorableSurface(const string &in material) {
    int dot=material.findLast(".");
    if (dot<0) return false;
    string name=material.substr(dot+1);
    return name=="M_BaseSurface_Metal" || name=="M_BaseSurface_Metal_UVTest" ||
        name=="MI_ArenaYellow" || name=="MI_Env_Smooth_Yellow_OLD" || name=="MI_Env_Smooth_Dark_OLD" ||
        name=="MI_Env_Glossy_White" || name=="MI_Env_Glossy_Red" || name=="MI_Env_Glossy_SkyBlue" ||
        name=="MI_Env_SkyBlue_Tiles" || name=="MI_Env_White_Concrete" || name=="MI_Env_SkyBlue_Concrete";
}

string PlayerMaterial(int slot) {
    if (slot<0 || slot>=int(playerSmoothColors.length())) return "";
    string name="MI_Env_"+playerSmoothColors[slot]+"_Smooth";
    return "/Game/Art/Materials/Environment/Materials/Instances_2/"+name+"."+name;
}

array<Offer@> catalogue;
array<int> offers;
array<string> additions;
array<double> buildSurfaceProbes;
string baseBeforeItems, baseAfterItems, buildFile, raceFile;
string expectedRaceKey;
double startX, startY, startZ, finishX, finishY, finishZ;
// PROTOTIP's goal faces along X. Keep just the opening and its immediate sides clear.
const array<double> finishHalf={115,400,400};
const array<double> startHalf={220,180,180};
int pieceId=-1, openingMap=-1;
array<double> safeTransform;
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

// Host setting: Limited keeps objects within 90%..110%, Unlimited allows 5%..1000% (as before 0.6.6).
bool scaleUnlimited=false;
double ScaleMin() { return scaleUnlimited?0.05:0.9; }
double ScaleMax() { return scaleUnlimited?10.0:1.1; }
string ScaleRange() { return scaleUnlimited?"5-1000%":"90-110%"; }

// Courses the host can choose in the lobby.
const array<string> MAP_FILES={"maps/party_base.balledit","maps/party_map2.balledit"};
const array<string> MAP_NAMES={"PROTOTIP","MAP 2"};
int mapChoice=0;

bool LoadCourse() {
    if (mapChoice<0 || mapChoice>=int(MAP_FILES.length())) mapChoice=0;
    string base=Plugins::ReadFile(MAP_FILES[mapChoice]);
    basePieceCount=Json::Count(base,"items");
    int key=base.findFirst("\"items\"");
    int open=key<0?-1:base.findFirst("[",key);
    int close=open<0?-1:ClosingBracket(base,open);
    if (close<0 || basePieceCount<2 || Json::Number(base,"worldSettings.levelData.levelPublishedFileId",1)>0) return false;
    baseBeforeItems=base.substr(0,close);
    baseAfterItems=base.substr(close);
    int starts=0, finishes=0;
    buildSurfaceProbes.resize(0);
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
        } else if (cls.findFirst("/BP_Track_Long1.")>=0 || cls.findFirst("/BP_Track_Short1.")>=0) {
            buildSurfaceProbes.insertLast(Json::Number(base,path+".x"));
            buildSurfaceProbes.insertLast(Json::Number(base,path+".y"));
            buildSurfaceProbes.insertLast(Json::Number(base,path+".z"));
        }
    }
    additions.resize(0);
    return starts==1 && finishes==1 && buildSurfaceProbes.length()>=3;
}

bool LoadCatalogue() {
    if (catalogue.length()>=3) return true;
    array<Offer@> entries;
    array<string>@ rows=Plugins::ReadFile("maps/object-catalogue.txt").split("\n");
    array<string>@ bounds=Plugins::ReadFile("maps/object-bounds.txt").split("\n");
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
        if (entries.length()>=bounds.length()) return false;
        array<string>@ box=bounds[entries.length()].split("|");
        if (box.length()!=6) return false;
        for (uint j=0;j<6;j++) offer.bounds.insertLast(parseFloat(box[j]));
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
        // Only the native editor's tagged mesh and ordinary decorative surfaces.
        // Animated mechanisms and their component materials stay as exported.
        if (offer.name!="Laser" && offer.name!="Elevator" &&
            Json::Count(item,"meshComponents")==1 && Json::String(item,"meshComponents.0.meshComponentTag")=="SKGMapEditor") {
            string materials="meshComponents.0.materialAssetPaths";
            for (int j=0;j<Json::Count(item,materials);j++) {
                string path=Json::String(item,materials+"."+j);
                if (IsColorableSurface(path) && offer.colorableMaterials.find(path)<0) offer.colorableMaterials.insertLast(path);
            }
        }
        entries.insertLast(offer);
    }
    if (entries.length()<3) return false;
    catalogue=entries;
    return true;
}

string MapSnapshot() {
    return baseBeforeItems+(additions.length()>0?","+join(additions,","):"")+baseAfterItems;
}

string BuildSnapshot() {
    // Native base items stay in the scene but are outside the editor's editable pieces.
    string map=join(MapSnapshot().split("\"bIsBaseItem\": false"),"\"bIsBaseItem\": true");
    return join(map.split("\"bIsBaseItem\":false"),"\"bIsBaseItem\":true");
}

string RemoveMap(const string &in file) {
    if (file=="" || Tracks::RemoveTemporaryMap(file)) return "";
    Log::Warn("Party Mode could not remove a temporary map.");
    return file;
}

void ClearPresentation() {
    Replay::StopGhosts();
    RemoveReplayBalls();
    ReleaseCamera();
    Race::HideBall(false);
    Hud::HideGame(false);
    Hud::HideEditor(false);
}

void CloseCourse(bool toMenu, bool viaEditor=true) {
    bool localRace=Race::OnTrack() && !Editor::IsOpen();
    string snapshot=localRace && toMenu && viaEditor?BuildSnapshot():"";
    ClearPresentation();
    ResetRaceClock();
    Race::ContinuousRespawn(false);
    if (toMenu) {
        if (localRace && viaEditor) StartExitViaEditor(snapshot);
        else if (Race::OnTrack() || Editor::IsOpen() || !UI::MainMenuShown()) Together::Leave();
    }
    buildFile=RemoveMap(buildFile);
    raceFile=RemoveMap(raceFile);
    additions.resize(0);
}

// ---- Leaving a race for the main menu.
// A race opened with Tracks::OpenLocal cannot be left by a plugin, and the game's own pause-menu
// "exit" does not leave it either (seen in a two-PC party). Together::Leave does return to the main
// menu from the editor, as the build phase already relies on. So open a temporary copy of the course
// in the editor and leave from there.
string exitFile="";
int exitOpening=-1;
double exitSince=-1, exitEditorAt=-1;
bool exitLeft=false, exitHint=false;

void StartExitViaEditor(const string &in snapshot) {
    if (exitSince>=0) return;
    exitFile=snapshot==""?"":Tracks::CreateTemporaryMap("party-exit",snapshot);
    if (exitFile!="") {
        array<string>@ paths=Together::SavedMaps();
        for (uint i=0; i<paths.length(); i++) {
            string path=paths[i];
            if (path.length()<=exitFile.length() || path.substr(path.length()-exitFile.length())!=exitFile) continue;
            exitOpening=Host::MapNumber();
            Together::HostNextEditor(false);
            if (Together::OpenMap(path)) {
                exitSince=Host::Time(); exitEditorAt=-1; exitLeft=false;
                Log::Info("PARTY leaving the race through the editor");
                return;
            }
            break;
        }
    }
    exitFile=RemoveMap(exitFile);
    exitHint=true;
    Log::Warn("PARTY could not open the editor to leave the race");
}

void UpdateExitRoute() {
    if (exitHint) {
        exitHint=false;
        if (Race::OnTrack() && !Race::IsPaused()) Race::SetPaused(true);
        window.visible=true;
        Notice("Press Esc and choose exit to return to the main menu.");
    }
    if (exitSince<0) return;
    double now=Host::Time();
    bool editorReady=Editor::IsOpen() && !Editor::IsTesting() && Host::MapNumber()!=exitOpening;
    if (!exitLeft && editorReady) {
        if (exitEditorAt<0) exitEditorAt=now;
        if (now-exitEditorAt>=1.0) {
            exitFile=RemoveMap(exitFile);
            Together::Leave();
            exitLeft=true;
        }
    } else if (exitLeft && !Editor::IsOpen() && !Race::OnTrack()) {
        exitSince=-1;
        Log::Info("PARTY back at the main menu");
    }
    if (exitSince>=0 && now-exitSince>60) {
        exitSince=-1;
        exitFile=RemoveMap(exitFile);
        if (Race::OnTrack() || Editor::IsOpen()) exitHint=true;
        Log::Warn("PARTY leaving through the editor timed out");
    }
}

bool OpenBuild() {
    ClearPresentation();
    Race::ContinuousRespawn(false);
    buildFile=Tracks::CreateTemporaryMap(session+"-build-"+roundNumber,BuildSnapshot());
    if (buildFile=="") return false;
    array<string>@ paths=Together::SavedMaps();
    openingMap=Host::MapNumber();
    Together::HostNextEditor(false);
    pieceId=-1;
    for (uint i=0; i<paths.length(); i++) {
        string path=paths[i];
        if (path.length()>buildFile.length() && path.substr(path.length()-buildFile.length())==buildFile)
            return Together::OpenMap(path);
    }
    return false;
}

bool BuildMapLoaded() {
    if (Host::MapNumber()==openingMap || !Editor::IsOpen() || Editor::IsTesting()) return false;
    // The Manager only lists editable pieces. PROTOTIP's fixed pieces, including
    // previous rounds, are loaded with the base map and are absent from Pieces().
    for (uint i=0;i<buildSurfaceProbes.length();i+=3) {
        double x=buildSurfaceProbes[i], y=buildSurfaceProbes[i+1], z=buildSurfaceProbes[i+2];
        double fraction=1;
        if (!Camera::Sweep(x,y,z+240,x,y,z-120,5,fraction) || fraction>=1) return false;
    }
    return true;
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
    string labels="", images="";
    for (uint i=0; i<3; i++) {
        uint pick=uint(parseUInt(seed.substr(i*8,8),16)) % pool.length();
        offers.insertLast(pool[pick]);
        pool.removeAt(pick);
        Offer@ offer=catalogue[offers[i]];
        string label=OfferLabel(offer.name);
        choiceLabels[i].text=label;
        choicePreviews[i].icon=offer.icon;
        choicePreviews[i].SetTooltip(label);
        labels+=(i==0?"":"|")+label;
        images+=(i==0?"":"|")+offer.icon;
    }
    Log::Info("PARTY offers="+labels);
    Log::Info("PARTY previews="+images);
}

string OfferLabel(string name) {
    array<string> prefixes={"Bevel_TC ","Bevel_F ","Bevel_H ","Bevel_C ","Bevel_T ","Bevel_P ","Q ","H ","M "};
    array<string> readable={"Tall Corner ","Beveled ","Half Bevel ","Corner ","Tall Bevel ","", "Quarter ","Half ",""};
    for (uint i=0; i<prefixes.length(); i++) {
        if (name.findFirst(prefixes[i])==0) { name=readable[i]+name.substr(prefixes[i].length()); break; }
    }
    name=join(name.split("Curve1"),"Track Curve");
    name=join(name.split("Curve2"),"Banked Curve");
    name=join(name.split("SideRamp"),"Side Ramp");
    name=join(name.split("RingKicker"),"Ring Ramp");
    name=join(name.split("RingScoop"),"Ring Scoop");
    name=join(name.split("CScoop"),"Corner Scoop");
    name=join(name.split("SCurve"),"S-Curve ");
    name=join(name.split("Kicker1"),"Jump Ramp");
    name=join(name.split("Kicker2"),"Steep Jump Ramp");
    name=join(name.split("Kicker"),"Jump Ramp");
    return name;
}

void ApplyPlayerMaterial(int piece, int index, int slot) {
    string color=PlayerMaterial(slot);
    if (color=="") return;
    const array<string>@ materials=catalogue[index].colorableMaterials;
    for (uint j=0;j<materials.length();j++) {
        if (Editor::CanRecolorMaterial(materials[j],color) &&
            !Editor::RecolorPiece(piece,materials[j],color)) Log::Warn("PARTY could not color "+catalogue[index].name);
    }
}

int SpawnOffer(int index, const array<double> &in transform, int slot) {
    array<string> classes={catalogue[index].classPath};
    array<int>@ made=Editor::SpawnPieces(classes,transform,false);
    if (made.length()!=1) return -1;
    ApplyPlayerMaterial(made[0],index,slot);
    return made[0];
}

bool ChooseOffer(int choice) {
    if (choice<0 || choice>=int(offers.length()) || selected>=0) return false;
    array<double> transform=InitialOfferTransform(offers[choice]);
    StartPieceProbe(offers[choice],transform);
    pieceId=SpawnOffer(offers[choice],transform,Index(Together::OwnId()));
    if (pieceId<0) return false;
    selected=choice;
    safeTransform=transform;
    return true;
}

array<double> InitialOfferTransform(int index) {
    // Separate initial locations by roster order so untouched choices do not overlap.
    double y=startY-715.0-350.0*Index(Together::OwnId());
    array<double> transform={startX+455,y,startZ+32,0,0,0,1,1,1};
    if (!BoundsClear(index,transform)) transform[0]=finishX-catalogue[index].radius-finishHalf[0]-25;
    return transform;
}

bool ReadOfferTransform(array<double> &out v) {
    v.resize(9);
    return pieceId>=0 && Editor::GetLocation(pieceId,v[0],v[1],v[2]) &&
        Editor::GetRotation(pieceId,v[3],v[4],v[5]) && Editor::GetScale(pieceId,v[6],v[7],v[8]);
}

void RestrictBuildSelection() {
    array<int>@ current=Editor::Selection();
    if (current.length()==0) return;
    bool keepDraft=!ownPlaced && pieceId>=0 && current.find(pieceId)>=0;
    if (keepDraft && current.length()==1) return;
    array<int> allowed;
    if (keepDraft) allowed.insertLast(pieceId);
    Editor::Select(allowed);
}

bool ResetOfferScale() {
    array<double> v;
    if (selected<0 || !ReadOfferTransform(v)) return false;
    v[6]=v[7]=v[8]=1.0;
    return RebuildOffer(v);
}

// The -5% / +5% buttons: change every axis by 5 points, staying inside 90%..110%.
bool StepOfferScale(double step) {
    array<double> v;
    if (ownPlaced || selected<0 || !ReadOfferTransform(v)) return false;
    for (uint i=6; i<9; i++) {
        double next=Math::floor((v[i]+step)*20+0.5)/20;
        v[i]=Max(ScaleMin(),-Max(-ScaleMax(),-next));
    }
    array<int>@ current=Editor::Selection();
    bool wasSelected=current.find(pieceId)>=0;
    if (!RebuildOffer(v)) return false;
    if (wasSelected) { array<int> again={pieceId}; Editor::Select(again); }
    return true;
}

// "Size 105%", or each axis when they differ.
string OfferSizeText() {
    array<double> v;
    if (selected<0 || !ReadOfferTransform(v)) return "";
    array<int> p={int(Math::floor(v[6]*100+0.5)),int(Math::floor(v[7]*100+0.5)),int(Math::floor(v[8]*100+0.5))};
    if (p[0]==p[1] && p[1]==p[2]) return "Size "+p[0]+"%";
    return "Size "+p[0]+"% / "+p[1]+"% / "+p[2]+"%";
}

// After a resize, bring each axis back inside 90%..110%. Returns true when it had to.
bool LimitOfferScale() {
    array<double> v;
    if (ownPlaced || selected<0 || !ReadOfferTransform(v)) return false;
    bool changed=false;
    for (uint i=6; i<9; i++) {
        double limited=Max(ScaleMin(),-Max(-ScaleMax(),-v[i]));
        if (Math::abs(limited-v[i])>0.0005) { v[i]=limited; changed=true; }
    }
    if (!changed) return false;
    array<int>@ current=Editor::Selection();
    bool wasSelected=current.find(pieceId)>=0;
    if (!RebuildOffer(v)) return false;
    if (wasSelected) { array<int> again={pieceId}; Editor::Select(again); }
    return true;
}

bool RebuildOffer(array<double> &in v) {
    array<int> old={pieceId};
    array<string> classes={catalogue[offers[selected]].classPath};
    array<int>@ made=Editor::ReplacePieces(old,classes,v,false);
    if (made.length()!=1) return false;
    pieceId=made[0];
    ApplyPlayerMaterial(pieceId,offers[selected],Index(Together::OwnId()));
    if (ValidTransform(offers[selected],v) && BoundsClear(offers[selected],v)) safeTransform=v;
    return true;
}

// A placement every client accepts: a known object with a sane transform. Keeping the start and
// finish clear is checked by the placing player (LockableHere), against the object's real shape.
bool ValidTransform(int index, const array<double> &in v) {
    if (index<0 || index>=int(catalogue.length()) || v.length()!=9) return false;
    for (uint i=0; i<6; i++) {
        double limit=i<3?1000000.0:3600.0;
        if (!(v[i]>=-limit && v[i]<=limit)) return false;
    }
    // Size stays inside the host's scale setting.
    for (uint i=6; i<9; i++) if (!(v[i]>=ScaleMin()-0.0005 && v[i]<=ScaleMax()+0.0005)) return false;
    return true;
}

// The object's whole bounding box stays out of both zones. Strict: a curved or hollow object's box
// also covers empty space. Used where the object is not in the editor yet, and as a fallback.
bool BoundsClear(int index, const array<double> &in v) {
    return !BlocksArea(catalogue[index].bounds,v,startX,startY,startZ,startHalf) &&
        !BlocksArea(catalogue[index].bounds,v,finishX,finishY,finishZ,finishHalf);
}

// ---- Real-shape check for the start and finish zones.
// Vertical sweeps cover both zones. Their hits are recorded when the build map loads, before any
// object of this round is in it. Later, a sweep that hits closer than that means the placed object
// itself reaches into the zone. Thin objects cannot slip between sweeps: they are 40 units apart
// with a 22-unit radius.
array<double> zoneRays, zoneBaseline;
bool sweepsSeePieces=false, probePending=false;
double probeAt=-1;
array<double> probeTransform, probeRays, probeBaseline;

double SweepHit(const array<double> &in rays, uint i) {
    double fraction=1;
    if (!Camera::Sweep(rays[i],rays[i+1],rays[i+2],rays[i+3],rays[i+4],rays[i+5],22,fraction)) return 1;
    return fraction<1?fraction:1;
}

void AddColumnRays(array<double> &inout rays, double x0, double y0, double z0, double hx, double hy, double top, double bottom) {
    int nx=int(Math::ceil(2*hx/40))+1, ny=int(Math::ceil(2*hy/40))+1;
    for (int i=0;i<nx;i++) for (int j=0;j<ny;j++) {
        double x=x0-hx+2*hx*i/Max(1.0,double(nx-1)), y=y0-hy+2*hy*j/Max(1.0,double(ny-1));
        rays.insertLast(x); rays.insertLast(y); rays.insertLast(top);
        rays.insertLast(x); rays.insertLast(y); rays.insertLast(bottom);
    }
}

void BuildZoneBaseline() {
    zoneRays.resize(0); zoneBaseline.resize(0);
    AddColumnRays(zoneRays,startX,startY,startZ,startHalf[0],startHalf[1],startZ+startHalf[2],startZ-startHalf[2]);
    AddColumnRays(zoneRays,finishX,finishY,finishZ,finishHalf[0],finishHalf[1],finishZ+finishHalf[2],finishZ-finishHalf[2]);
    for (uint i=0;i<zoneRays.length();i+=6) zoneBaseline.insertLast(SweepHit(zoneRays,i));
    sweepsSeePieces=false; probePending=false;
}

bool PieceInZones() {
    for (uint i=0;i<zoneRays.length();i+=6)
        if (SweepHit(zoneRays,i)<zoneBaseline[i/6]-0.01) return true;
    return false;
}

// Before trusting the sweeps, check once per round that they hit editor objects at all.
void StartPieceProbe(int index, const array<double> &in v) {
    probeTransform=v; probeRays.resize(0); probeBaseline.resize(0);
    array<double>@ b=catalogue[index].bounds;
    AddColumnRays(probeRays,v[0]+b[0],v[1]+b[1],0,b[3]*0.8,b[4]*0.8,v[2]+b[2]+b[5]+20,v[2]+b[2]-b[5]-20);
    for (uint i=0;i<probeRays.length();i+=6) probeBaseline.insertLast(SweepHit(probeRays,i));
    probePending=true; probeAt=Host::Time()+0.15;
}

void UpdatePieceProbe() {
    if (!probePending || Host::Time()<probeAt) return;
    probePending=false;
    array<double> v;
    if (!ReadOfferTransform(v)) return;
    for (uint i=0;i<3;i++) if (Math::abs(v[i]-probeTransform[i])>1) {
        Log::Info("PARTY shape check skipped, object moved (bounding box) round="+roundNumber);
        return;   // moved already: keep the strict check
    }
    for (uint i=0;i<probeRays.length();i+=6)
        if (SweepHit(probeRays,i)<probeBaseline[i/6]-0.01) { sweepsSeePieces=true; break; }
    Log::Info("PARTY shape check "+(sweepsSeePieces?"on":"off (bounding box)")+" round="+roundNumber);
}

// Can the player lock the object where it is now?
bool LockableHere(int index, const array<double> &in v) {
    if (!ValidTransform(index,v)) return false;
    return sweepsSeePieces?!PieceInZones():BoundsClear(index,v);
}

bool BlocksArea(const array<double> &in bounds,const array<double> &in v,double x0,double y0,double z0,
    const array<double> &in areaHalf) {
    const double degrees=0.017453292519943295;
    double sp=Math::sin(v[3]*degrees), cp=Math::cos(v[3]*degrees);
    double sy=Math::sin(v[4]*degrees), cy=Math::cos(v[4]*degrees);
    double sr=Math::sin(v[5]*degrees), cr=Math::cos(v[5]*degrees);
    // Columns are the object's local axes in world space, including its pitch and roll.
    array<double> axes={cp*cy,cp*sy,sp, sr*sp*cy-cr*sy,sr*sp*sy+cr*cy,-sr*cp,
                        -cr*sp*cy-sr*sy,-cr*sp*sy+sr*cy,cr*cp};
    array<double> delta={v[0]-x0,v[1]-y0,v[2]-z0};
    array<double> half(3);
    for (uint i=0;i<3;i++) {
        half[i]=bounds[3+i]*Math::abs(v[6+i]);
        for (uint j=0;j<3;j++) delta[j]+=axes[3*i+j]*bounds[i]*v[6+i];
    }
    // Separating-axis test between the rotated object bounds and the protected box.
    for (uint i=0;i<3;i++) {
        double objectSpan=0, finishSpan=0, projected=0;
        for (uint j=0;j<3;j++) {
            objectSpan+=half[j]*Math::abs(axes[3*j+i]);
            finishSpan+=areaHalf[j]*Math::abs(axes[3*i+j]);
            projected+=delta[j]*axes[3*i+j];
        }
        if (Math::abs(delta[i])>=areaHalf[i]+objectSpan || Math::abs(projected)>=half[i]+finishSpan) return false;
        uint j=(i+1)%3,k=(i+2)%3;
        for (uint a=0;a<3;a++) {
            double x=axes[3*a+j],y=axes[3*a+k];
            if (Math::abs(x)+Math::abs(y)<0.000001) continue;
            double span=areaHalf[j]*Math::abs(y)+areaHalf[k]*Math::abs(x);
            for (uint b=0;b<3;b++) if (a!=b)
                span+=half[b]*Math::abs(axes[3*b+k]*x-axes[3*b+j]*y);
            if (Math::abs(delta[k]*x-delta[j]*y)>=span) return false;
        }
    }
    return true;
}

string EncodePlacement(int index, const array<double> &in transform) {
    if (!ValidTransform(index,transform)) return "";
    string packet=""+index;
    for (uint i=0; i<transform.length(); i++) packet+="|"+formatFloat(transform[i],"",0,9);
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

string MapItem(const string &in packet, int slot) {
    int index;
    array<double> v;
    if (!DecodePlacement(packet,index,v)) return "";
    // Unreal rotator (pitch, yaw, roll) to its serialized FQuat.
    double halfDegrees=0.008726646259971648;
    double p=v[3]*halfDegrees, y=v[4]*halfDegrees, r=v[5]*halfDegrees;
    double sp=Math::sin(p), cp=Math::cos(p), sy=Math::sin(y), cy=Math::cos(y);
    double sr=Math::sin(r), cr=Math::cos(r);
    string itemTail=catalogue[index].afterTransform;
    string color=PlayerMaterial(slot);
    if (color!="") {
        const array<string>@ materials=catalogue[index].colorableMaterials;
        for (uint j=0;j<materials.length();j++) {
            if (Editor::CanRecolorMaterial(materials[j],color)) {
                string original=Json::Quote(materials[j]);
                itemTail=join(itemTail.split(original),Json::Quote(color));
                itemTail=join(itemTail.split("'"+materials[j]+"'"),"'"+color+"'");
            }
        }
    }
    return catalogue[index].beforeTransform+"{\"rotation\":"+
        XYZ(cr*sp*sy-sr*cp*cy,-cr*sp*cy-sr*cp*sy,cr*cp*sy-sr*sp*cy)+
        ",\"w\":"+formatFloat(cr*cp*cy+sr*sp*sy,"",0,10)+"},\"translation\":"+
        XYZ(v[0],v[1],v[2])+"},\"scale3D\":"+XYZ(v[6],v[7],v[8])+"}}"+itemTail;
}

void ShowCourseOverview() {
    Hud::HideGame(true);
    Race::HideBall(true);
    window.visible=true;
    if (mapChoice==0) {
        // Wide oblique view of PROTOTIP, with the goal left and the near start right.
        StartFreeCam(-2700,-5300,11550,-39,68);
        return;
    }
    // Other courses: look across the middle of the start-to-finish line from the side.
    double dx=finishX-startX, dy=finishY-startY;
    double length=Max(1.0,Math::sqrt(dx*dx+dy*dy));
    double sx=-dy/length, sy=dx/length;            // sideways, in the ground plane
    double distance=length*0.62+1500, height=distance*0.62;
    double mx=(startX+finishX)/2, my=(startY+finishY)/2, mz=(startZ+finishZ)/2;
    double yaw=Math::atan2(sy,sx)*57.29577951308232;
    StartFreeCam(mx-sx*distance,my-sy*distance,mz+height,-Math::atan(height/distance)*57.29577951308232,yaw);
}

// ---- Free camera for the Ready view, the replay, the results and the final standings.
// A race has no free camera of its own (the editor has one), so this works like the editor's:
// hold the right mouse button to look around, W A S D to move, Q and E for down and up,
// Shift to go faster.
bool freeCam=false;
double camX=0, camY=0, camZ=0, camPitch=0, camYaw=0;
float camMouseX=-1, camMouseY=-1;

void StartFreeCam(double x, double y, double z, double pitch, double yaw) {
    if (freeCam && Camera::IsTaken()) return;   // keep where the player has moved it
    if (!Camera::Take() && !Camera::IsTaken()) return;
    camX=x; camY=y; camZ=z; camPitch=pitch; camYaw=yaw;
    camMouseX=-1;
    freeCam=true;
    Camera::Set(camX,camY,camZ,camPitch,camYaw,76);
}

void ReleaseCamera() {
    freeCam=false;
    Camera::Release();
}

double camSpeed=1.0;

void UpdateFreeCam(float dt) {
    if (!freeCam) return;
    if (!Camera::IsTaken()) { freeCam=false; return; }
    bool look=Input::Down(Input::MouseRight);
    // Mouse wheel changes the camera speed, like in the editor.
    float wheel=Input::Wheel();
    if (wheel>0) camSpeed=-Max(-8.0,-camSpeed*1.25);
    else if (wheel<0) camSpeed=Max(0.25,camSpeed/1.25);
    float mx=0, my=0;
    if (look && Input::MousePosition(mx,my)) {
        if (camMouseX>=0) {
            camYaw+=(mx-camMouseX)*0.25;
            camPitch=Max(-89.0,-Max(-89.0,-(camPitch-(my-camMouseY)*0.25)));
        }
        camMouseX=mx; camMouseY=my;
    } else camMouseX=-1;
    if (look) {
        double step=(Input::Down(Input::Shift)?3600.0:1400.0)*camSpeed*Max(0.0,-Max(-0.1,-double(dt)));
        const double r=0.017453292519943295;
        double cp=Math::cos(camPitch*r), sp=Math::sin(camPitch*r), cy=Math::cos(camYaw*r), sy=Math::sin(camYaw*r);
        double forward=(Input::Down(Input::W)?1:0)-(Input::Down(Input::S)?1:0);
        double right=(Input::Down(Input::D)?1:0)-(Input::Down(Input::A)?1:0);
        double up=(Input::Down(Input::E)?1:0)-(Input::Down(Input::Q)?1:0);
        camX+=step*(forward*cp*cy-right*sy);
        camY+=step*(forward*cp*sy+right*cy);
        camZ+=step*(forward*sp+up);
    }
    Camera::Set(camX,camY,camZ,camPitch,camYaw,76);
}
