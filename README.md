# Ballest Party Mode

Build and race a track together in Ballest of Them All. One player hosts a party for **2–4 players total**. Everyone adds one object to the same evolving PROTOTIP course each round, then drives their own local copy of the track.

![Round results after a shared replay](replay-results.png)

## Play

Requires the official Ballest Plugin Manager **0.38.0 or newer**. Everyone in the party should use the same Party Mode version.

1. Open **Ballest Party Mode** from the main menu and select **Host Party**. Drag the menu by its background or close it with **X**. Use **End Party** or **Leave Party** to leave the lobby. Invite friends through Steam or share the invite code. Friends can paste the code into the Party Mode menu.
2. Choose the build time, race time (up to 180 s) and number of rounds, then select **Start** when everyone is connected.
3. Pick one of the three offered objects. Use **W** to move it, **E** to rotate it and **R** to scale it. **Reset scale** restores the original size. **Lock in object** confirms its transform. The build timer can also confirm the placement. The other players see an outline as you move the draft and the object itself once it is locked. Compatible surfaces take the player slot’s color: red, blue, green or yellow. Special materials keep their original appearance.
4. Review the track from the wide camera and select **Ready**. The race starts when everyone is ready and the camera returns to the ball. Falling or pressing restart returns you to the start or checkpoint while the same clock keeps running.
5. Finish before time runs out. The replay shows the available ghosts of verified finishers and reveals each place and time. An unavailable or inconsistent finish recording is shown as unverified. Players who did not finish appear as DNF. If there are no ghosts to show, the round goes straight to results.
6. Results stay on screen for five seconds before the next build. Earlier objects stay on the course. **Vote to Skip Race** and **Give Up** are in the top-right Party Mode panel. Give Up (click twice to confirm) ends your run at once as a DNF, with no ghost in the replay. Hold **Alt** to free the cursor while driving. During a replay, use **Vote to Skip Replay**.
7. After the last round everyone sees the **final standings**: a podium for the top three, a wide view of the finished course, and a table for every player. The player with the most round wins is the winner. Equal wins are decided by the best average time over all rounds, where a DNF counts as the race time limit. Select **Exit to Menu** to leave.
8. Guests can select **Leave Party** in the panel or pause menu and confirm. The host and remaining guests can keep playing. The host can end the session with **End Party**, and the guests can close the resulting notice.

## Plugin contents

The plugin contains AngelScript, the original PROTOTIP course, and map-item templates for the in-game editor objects. The templates refer to models and icons already installed with the game. Each participant edits and races a temporary copy, which the plugin removes as it changes phases or exits.

Party Mode measures time from the first active frame of each local attempt. It reads ball samples through the Manager and sends a replay only after the game confirms a finish. The results and the time limit use the same Party Mode clock.

The plugin code and the original PROTOTIP map are available under the [MIT License](LICENSE). Ballest's models, textures and other game assets remain part of the game.

## Changes in 0.6.7

- **Size buttons.** In the build phase, **Size -5%** and **Size +5%** sit next to Reset scale, so 90%, 95%, 100%, 105% and 110% are one click away. The panel shows the current size, for example "Size 105% (90-110%)".
- **Editor toolbar in the build phase.** The editor's own toolbar is visible again: move, rotate and scale tools, grid, angle snap and camera speed. Pieces from the editor's catalogue are not part of the party: only your offered object goes into the race.
- **Object size mode.** First setting in the party menu: **Limited** (90–110%, new in 0.6.6) or **Unlimited** (5–1000%, as before). The host's choice applies to everyone.
- **Camera speed on the mouse wheel** for the free camera (Ready view, replay, results, standings).

## Changes in 0.6.6

- **Fairer tiebreak.** Equal round wins are now decided by the average time over every round, and a DNF counts as the full race time limit. Giving up to protect your average no longer pays off.
- **Real-shape start and finish check.** Before, the object's whole bounding box had to stay clear of the start and finish, so long curved or hollow objects were often refused while not touching anything. The check now sweeps the start and finish areas and refuses an object only where its actual shape reaches in. If the sweeps cannot see editor objects, the old bounding-box check is used.
- **Free camera** on the Ready view, during the replay, on the results and on the final standings: hold the right mouse button to look around, W A S D to move, Q and E for down and up, Shift to go faster.
- **Waiting status.** The panel shows who the party is waiting for, with replay transfer progress or "connecting..." for a player who has not been heard from for a few seconds, so a long wait no longer looks frozen.
- **Map choice.** Before Start, the host picks the course with **Change Map**: PROTOTIP or MAP 2. Everyone in the party gets the host's choice.
- **Secret results.** During a race nobody sees how many players have finished. Results appear only after everyone is done.
- **Size limited to ±10%.** An object can be resized to 90–110% on each axis. A larger change snaps back when the mouse button is released.
- **Start box.** Like the finish, the start area now has a box outline. Both boxes show only in the build phase.
- **Bounding-box outline.** If the real-shape check cannot see editor objects, a white box shows your object's full bounding box in the build phase, so you can see exactly what has to stay clear of the start and finish.

## Changes in 0.6.5

- **Exit to Menu, End Party and Leave Party now reach the main menu from a race.** A plugin cannot leave a race it opened, and in a two-PC party the game's own pause-menu exit did not leave it either. Party Mode now opens a temporary copy of the course in the editor and leaves from there, the same way each build phase starts. If that fails, the pause menu opens with a hint.

## Changes in 0.6.4

Follow-up to the registry review of 0.6.3:

- A guest no longer removes the host when Steam briefly leaves the host out of the member list. Only the host decides who left; guests follow the host's heartbeat roster, so every client agrees on who is still playing.
- Guests no longer remove other guests on their own after a link problem. They keep the link and leave the decision to the host.
- If the replay still is not ready after 120 s, the host uses the replay cut, so guests waiting for a recording reach the same results.
- A player removed by the host is told why: lost connection, a different track or not ready in time.
- If the host leaves before the final standings reach a guest, that guest shows the standings it kept itself. The host also waits up to 20 s for the standings to arrive before leaving.
- Object scale is limited to 0.05–10 on each axis (no mirrored or huge objects). 0.6.6 narrows this to 0.9–1.1.

## Changes in 0.6.3

- **Exit to Menu** on the final standings closes the party and opens the game's pause menu; choose **Exit** there to reach the main menu. Before, the button left the course loaded with no way forward. (A plugin cannot leave a local race by itself.)
- Podium names sit below the heading, and long names are shortened on the podium blocks (the table shows them in full).

## Changes in 0.6.2

- **Final standings and podium** after the last round. The winner is the player with the most round wins. Each player also shows an average time over the rounds they finished, which decides ties. A tie on round wins goes to the better average, then to fewer DNFs. Players who left are listed last and are not placed on the podium.

## Changes in 0.6.1

- **Give Up** button during the race: two clicks end your run as a DNF (shown as "DNF (gave up)"), with no ghost in the replay. Vote to Skip Race stays as before.
- The race time limit is now **1–180 s** (was up to 600 s). Shorter races keep replay transfers small and fast.

- One player with a broken connection, a stopped plugin or a different track no longer ends the party for everyone. The host removes that player and the others continue. Only losing the host ends the party.
- Every client sends a small heartbeat. The host shares who is still in the party, so all clients wait for the same players. A guest that loses the host for 60 s gets a clear message.
- A player who reaches the next round first no longer kicks a slower player. The slower client takes the message once it gets there.
- Ready starts automatically after 60 s. The host removes a player who is still not ready after 180 s, and skips a placement that has not arrived 45 s after the build timer.
- A local race that does not start counts as DNF instead of ending the party.
- The lobby is locked while a party is running.
- The per-frame script budget is 250 ms, so a heavy frame (finishing a long replay) cannot get the plugin stopped.

## Test status

Version 0.6.6 was tested in two sandboxed game copies with the official Manager 0.38.0 (31/31 checks, including the real-shape start and finish check being active and the new tiebreak). Version 0.6.4 was played over Steam on two PCs: building, races, Vote to Skip Race, Vote to Skip Replay, DNF and a full party all worked; only leaving the course for the main menu did not (fixed in 0.6.5). Version 0.6.5 was tested in two sandboxed game copies with the official Manager 0.38.0, including Exit to Menu from the final standings reaching the main menu for host and guest. Version 0.6.4 was also tested in two sandboxed game copies on one PC with the official Manager 0.38.0 (the same checks as 0.6.2 below, plus the pause menu after Exit to Menu). Version 0.6.2 was tested in two sandboxed game copies on one PC with the official Manager 0.38.0: race time limit, build timer auto-lock, matching maps and player colors, auto Ready, Give Up with confirmation and no ghost, unanimous race skip, final standings on both copies, and a guest closing the game mid-race while the host continued to the next round. That test found the Exit to Menu issue fixed in 0.6.3.


Version 0.6.0 was tested in two isolated game copies on one Windows PC with the official Manager 0.38.0. The copies loaded identical round maps with red and blue placements and kept those placements in the next round. The test also covered Reset scale, a confirmed placement appearing on the other client, an elevator retaining its original material, staggered Ready, and automatic progression after both players voted to skip the race. A subsequent round showed both finishers in a shared replay and moved both clients into the next build. Sandbox controls were used to reach the finish.

The 0.5.12 candidate was tested with isolated local instances on the official Manager 0.38.0. With three participants, a guest left from the build menu in one session and disconnected during a race in another. The host and the remaining guest continued into the following round. The normal host end notice, guest Close, removal of temporary maps and preservation of a manually saved test map were also checked.

Version 0.5.11 completed three consecutive rounds in two isolated game copies with the official Manager 0.37.0 on one Windows PC. The test covered joining by code, build timeout and confirmed placement on the other client, matching cumulative maps, the wide Ready camera and the native race camera, two finishers, one DNF, two DNFs, host-only End Party, guest Close, and temporary map cleanup. Game test controls were used to reach the goal.

An earlier test package was played over Steam on two separate PCs and exposed several placement and round progression issues. Version 0.6.0 still needs a two-PC Steam test.
