# Ballest Party Mode

Build and race a track together in Ballest of Them All. One player hosts a party for **2–4 players total**. Everyone adds one object to the same evolving PROTOTIP course each round, then drives their own local copy of the track.

![Round results after a shared replay](replay-results.png)

## Play

Requires the official Ballest Plugin Manager **0.37.0 or newer**. Everyone in the party should use the same Party Mode version.

1. Open **Ballest Party Mode** from the main menu and select **Host Party**. Invite friends through Steam or share the invite code. Friends can paste the code into the Party Mode menu.
2. Choose the build time, race time and number of rounds, then select **Start** when everyone is connected.
3. Pick one of the three offered objects. Use **W** to move it, **E** to rotate it and **R** to scale it. **Reset scale** restores the original size. **Lock in object** confirms its transform. The build timer can also confirm the placement. The other players see an outline as you move the draft and the object itself once it is locked.
4. Review the track from the wide camera and select **Ready**. The race starts when everyone is ready and the camera returns to the ball. Falling or pressing restart returns you to the start or checkpoint while the same clock keeps running.
5. Finish before time runs out. The party waits for every result. The replay shows the available ghosts of finishers and reveals each place and time. Players who did not finish appear as DNF in the results. If everyone has a DNF, the round goes straight to results.
6. Results stay on screen for five seconds before the next build. Earlier objects stay on the course. Use **Vote to Skip Replay** or find **Vote to Skip Race** in the race pause menu. The host can end the party after confirming **End Party**. Guests can select **Close** after the session ends.

## Plugin contents

The plugin contains AngelScript, the original PROTOTIP course, and map-item templates for the in-game editor objects. The templates refer to models and icons already installed with the game. Each participant edits and races a temporary copy, which the plugin removes as it changes phases or exits.

Party Mode measures time from the first active frame of each local attempt. It reads ball samples through the Manager and sends a replay only after the game confirms a finish. The results and the time limit use the same Party Mode clock.

The plugin code and the original PROTOTIP map are available under the [MIT License](LICENSE). Ballest's models, textures and other game assets remain part of the game.

## Test status

Version 0.5.11 completed three consecutive rounds in two isolated game copies with the official Manager 0.37.0 on one Windows PC. The test covered joining by code, build timeout and confirmed placement on the other client, matching cumulative maps, the wide Ready camera and the native race camera, two finishers, one DNF, two DNFs, host-only End Party, guest Close, and temporary map cleanup. Game test controls were used to reach the goal.

An earlier test package was played over Steam on two separate PCs and exposed several placement and round progression issues. Version 0.5.11 still needs a two-PC Steam test.
