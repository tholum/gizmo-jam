# Sumo

Six robots compete on a fixed, raised ring for 90 seconds. A ring-out earns one
point for the last opponent to land a shove in the preceding two seconds.
Self-falls with no recent opponent shove award no point. Robots return near
the center after 1.4 seconds with brief protection. The highest score wins,
and an equal top score is a draw.

Steer with WASD, arrow keys, a stick, a D-pad, or a left-thumb drag. Release
movement to plant your feet and resist shoves. Space, pad A, or a right tap
throws a directional palm shove after a visible windup. It takes 1.4 seconds
to recharge. During the spawn shield, a robot can move but cannot give or
receive a shove.

The host resolves all shoves on the same tick before moving fighters and
awarding points. Bots aim, sidestep incoming palms, and the cautious ones
plant their feet near the edge when an armed rival squares up to them.

## The hall

The dohyo is a clay drum with a straw-bale lip (four bales sit a step out,
as on a real ring), two shikiri lines, and a bright pool of light in the
middle. A robot that goes over the lip hops, tumbles and lands on the padded
indigo crash mats below, lies there for a second, and is gone before it drops
back in from the rafters under a team-tinted shield bubble. A red cushion
wall, paper lanterns, four corner posts with tassels and four tiers of robot
fans surround the pit. The fans bounce on every ring-out, at the start, and
through the last ten seconds, when the ring's edge band also pulses red.

## Feel

- **Windup:** the robot crouches, leans back and draws its palms in while the
  shove cone fills with chevrons. Local players hear a short swell.
- **Strike:** a lunge with arms thrown forward and an air puff at the palms.
- **Impact:** sparks, a shockwave ring and a dust puff at the contact point, a
  75 ms hit-stop on the victim, a white flash and squash, then a stagger that
  leans with the shove and skid dust while the knockback carries it. A palm
  slap plays, louder when a local player is involved or the shove is big.
- **Brace:** a planted robot drops into a low stance with toe marks on the
  clay and a stomp for local players. A braced robot that takes a palm shows a
  mint ring, and a local one gets a **BRACED!** popup.
- **Ring-out:** a **RING OUT!** popup in the scorer's colour, **+1** over the
  scorer, a falling whistle, a drum hit and a crowd cheer, then a thump and a
  dust burst on the mat. The announcer calls the first ring-out, every local
  score, a double ring-out, three in fifteen seconds ("Unstoppable!") and a new
  sole leader.
- **Camera:** short shakes on shoves (stronger when a local player gives or
  takes one), ring-outs, landings and a local drop-in. The menu never shakes.
- **HUD:** larger scores that pop when they change, a gold **1ST** chip on
  the leaders, and a clock that turns red and thumps once a second through the
  last ten.
- **Results:** the winner stands alone in the middle at nearly twice the
  size, with sparks and rings, and the camera closes in.

Everything above is presentation read from the net v1 seat rows, so any host
and guest pair draws the same round. `net` stays 1.

## Graphics levels

Low bakes the two lights into the scenery, draws the pit and plank floor
without seams, and skins the lightest robot mesh (the winner keeps
Balanced's). A software rasteriser on Low also hides the fans and spawns
fewer particles. Balanced and High light the scenery for real, and High
skins the full robot.

## Audio

The pack carries its own ElevenLabs sound effects (palm, windup, whiff,
stomp, fall, land, drop, cheer, drum) and four announcer lines in the core's
announcer voice, about 150 KB in all. The countdown, "Ten seconds!", "Time's
up!" and the results calls stay with the core.

## Tests

Run the rules test from the repository root with Godot 4.5.1. Besides the
rules, it checks the bots' brace and, with a guest model rebuilt from
snapshots, that the arena shows the windup, strike, hit, ring-out, mat
landing, drop-in and shield, and the champion.

```sh
godot --headless --path . --script res://games/sumo/tests/rules_test.gd
python3 tools/build.py --pack sumo
```
