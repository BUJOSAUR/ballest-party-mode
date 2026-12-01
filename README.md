# Ballest Party Mode

Build and race a track together in Ballest of Them All. One player hosts a party for **2–4 players total**. Everyone adds one object to the same evolving PROTOTIP course each round, then drives their own local copy of the track.

![Round results after a shared replay](replay-results.png)

## Play

Requires the official Ballest Plugin Manager **0.37.0 or newer**. Everyone in the party should use the same Party Mode version.

1. Open **Ballest Party Mode** from the main menu and select **Host Party**. Invite friends through Steam or share the invite code. Friends can paste the code into the Party Mode menu.
2. Choose the build time, race time and number of rounds, then select **Start** when everyone is connected.
3. Pick one of the three offered objects. Use **W** to move it, **E** to rotate it and **R** to scale it in the editor. **Reset scale** restores its original size. **Lock in object** saves its position and rotation and limits its size to 90–110% of the original. Everyone's objects appear together on the shared race map after placement.
4. When the shared race map loads, select **Ready** in the Party Mode panel. The game starts everyone's local attempt after the last player is ready. Falling or pressing restart returns you to the start or checkpoint while the same clock keeps running.
5. Finish before time runs out. The party waits for every result. If at least two players finish, it shows their named ghosts together and reveals each time and place at the finish. A DNF appears in the results and never adds a ghost. With fewer than two finishers, the round goes straight to results.
6. Results stay on screen for five seconds before the next build. The host can select **Show results** during replay to go straight to the standings. Earlier objects stay on the course. Select **End Party** to leave.

## Plugin contents

The plugin contains AngelScript, the original PROTOTIP course, and map-item templates for the in-game editor objects. The templates refer to models and icons already installed with the game. Each participant edits and races a temporary copy, which the plugin removes as it changes phases or exits.

Party Mode measures time from the first active frame of each local attempt. It reads ball samples through the Manager and sends a replay only after the game confirms a finish. The results and the time limit use the same Party Mode clock.

The plugin code and the original PROTOTIP map are available under the [MIT License](LICENSE). Ballest's models, textures and other game assets remain part of the game.

## Test status

Version 0.5.1 was tested with two isolated game copies and the official Manager 0.37.0 on one Windows PC. The test covered joining by code, recovering the editor and draft after T, clamping both objects on matching cumulative maps, recovering from a native Play before Ready, synchronized Ready, R and falling without a timer reset, two-ghost replay, the host's results fallback, and automatic progression. Game test controls were used to reach the goal. Version 0.5.0 was tried over Steam on separate PCs and exposed issues this hotfix addresses. Version 0.5.1 still needs a two-PC Steam retest.
