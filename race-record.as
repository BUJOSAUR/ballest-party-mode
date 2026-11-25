// Samples only the local ball. A recording is emitted only after the native
// finish flag, using the same Party Mode clock as the deadline and HUD.
array<string> runPositions, runRotations, runVelocities, runView, runTimes;
double runClockStart=-1, lastSample=-1;

void ClearRunSamples() {
    runPositions.resize(0);
    runRotations.resize(0);
    runVelocities.resize(0);
    runView.resize(0);
    runTimes.resize(0);
    runClockStart=-1;
    lastSample=-1;
}

double PartyRaceElapsed() {
    return runClockStart<0?0.0:Max(0.0,Host::Time()-runClockStart);
}

string VectorJson(double x,double y,double z) {
    return "{\"x\":"+formatFloat(x,"",0,1)+",\"y\":"+formatFloat(y,"",0,1)+",\"z\":"+formatFloat(z,"",0,1)+"}";
}

string RotationJson(double pitch,double yaw,double roll) {
    return "{\"pitch\":"+formatFloat(pitch,"",0,1)+",\"yaw\":"+formatFloat(yaw,"",0,1)+
        ",\"roll\":"+formatFloat(roll,"",0,1)+"}";
}

bool ReadBallField(const string &in line, double &out x, double &out y, double &out z) {
    array<string>@ fields=line.split(" ");
    if (fields.length()!=4) return false;
    x=parseFloat(fields[1]); y=parseFloat(fields[2]); z=parseFloat(fields[3]);
    return x>=-10000000 && x<=10000000 && y>=-10000000 && y<=10000000 && z>=-10000000 && z<=10000000;
}

void CaptureRaceSample(double time, bool finished=false) {
    if (!finished && time-lastSample<0.125) return;
    array<string>@ state=Race::SaveBall().split("\n");
    double x=0,y=0,z=0,pitch=0,yaw=0,roll=0,vx=0,vy=0,vz=0;
    double viewPitch=0,viewYaw=0,viewRoll=0;
    if (state.length()==0 || !ReadBallField(state[0],x,y,z)) {
        if (!finished || runPositions.length()==0) return;
        x=finishX; y=finishY; z=finishZ;
    }
    if (state.length()>2) {
        if (!ReadBallField(state[1],pitch,yaw,roll)) { pitch=0; yaw=0; roll=0; }
        if (!ReadBallField(state[2],vx,vy,vz)) { vx=0; vy=0; vz=0; }
    }
    if (state.length()>4 && !ReadBallField(state[4],viewPitch,viewYaw,viewRoll)) {
        viewPitch=0; viewYaw=0; viewRoll=0;
    }
    if (time<=lastSample) return;
    lastSample=time;
    runTimes.insertLast(formatFloat(time,"",0,6));
    runPositions.insertLast(VectorJson(x,y,z));
    runVelocities.insertLast(VectorJson(vx,vy,vz));
    runRotations.insertLast(RotationJson(pitch,yaw,roll));
    runView.insertLast(RotationJson(viewPitch,viewYaw,viewRoll));
}

string FinishRecording(double finish) {
    CaptureRaceSample(finish,true);
    if (runPositions.length()<2) return "";
    return "{\"levelName\":"+Json::Quote(Race::TrackName())+
        ",\"bestTime\":"+formatFloat(finish,"",0,6)+",\"username\":"+Json::Quote(Together::OwnName())+
        ",\"locations\":["+join(runPositions,",")+"],\"elapsedTime\":["+join(runTimes,",")+
        "],\"rotation\":["+join(runRotations,",")+"],\"velocities\":["+join(runVelocities,",")+
        "],\"controlRotations\":["+join(runView,",")+
        "],\"skinMaterial\":\"None\",\"ghostSkinMaterial\":\"None\",\"accessory\":\"None\","+
        "\"accessoryGhostMaterial\":\"None\",\"?SpecialSkinClass\":\"None\",\"?CheckpointSplits\":[],"+
        "\"timestamp\":\"1970.01.01-00.00.00\","+
        "\"steamId\":{\"result\":1},\"ballerSkinPrefs\":{\"bBasicBallTexture\":true,\"bBasicBallGloss\":true,\"basicBallTextureSliderValue\":0}}";
}
