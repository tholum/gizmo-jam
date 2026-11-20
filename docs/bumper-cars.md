# Bumper Cars

Six cars share a floating dock with an open edge. Steer with WASD, the arrow
keys, a gamepad stick or D-pad, or the left touch zone. Space, A, or a tap on
the right touch zone boosts in the steering direction. Boost recharges in
3.6 seconds. Cars carry momentum and transfer it on contact, so passing
close to the edge is risky even after letting go of the controls.

The outermost ring flashes amber for four seconds before sinking. Any car
still on that ring falls into the water. During the warning the doomed rim's
bulbs flash red and the next rim's bulbs light up, so the new edge is visible
before the drop. The ring rumbles in its last second, then lurches and slides
under. Sunken rings stay visible as a dark shape below the surface.

| Seconds from GO | Playable radius | Event |
| ---: | ---: | --- |
| 0 | 14.0 | All five removable rings are in play |
| 22 | 11.7 | First ring sinks |
| 42 | 9.4 | Second ring sinks |
| 60 | 7.1 | Third ring sinks |
| 76 | 4.9 | Fourth ring sinks |
| 89 | 2.9 | Only the centre remains |
| 102 | 2.9 | Time limit |

The last car afloat wins immediately. At the time limit, the surviving car
with the most knockouts wins. Equal survivors share the win. If all remaining
cars fall together, the cars that went out last draw. The host simulates
movement and collisions and sends the same round state to every guest. Bots
fill open seats and look ahead to brake for the edge and move inward before
a ring sinks.

## What you see and hear

- **Cars and drivers.** Each car carries a robot driver in the seat colour
  and a whip antenna with a lamp. The lamp glows in the car's colour when
  boost is ready, sits dark while it charges, and pops when it recharges.
  The plate's bar fills and flashes at the same moment.
- **Motion.** Cars pitch under acceleration and braking, roll out of turns,
  and the antenna swings behind. A hit squashes both cars, flashes them,
  rocks them away from the blow, throws sparks and a star, and plays the
  driver's hit reaction. Boosting shows exhaust flames, a ribbon and a puff.
- **Falls.** A car tips over the edge nose first, throws up a water column
  and foam, bobs a moment, then sinks. **KO!** pops over the victim in the
  attacker's colour. **SPLASH!** marks a fall with no attacker.
- **Camera.** Hits on a local car, big hits, ring drops and a local fall
  shake the view a little. With two cars left the camera leans in on the
  duel, and at the finish it closes on the last car afloat, which spins,
  bounces, gets a spotlight and confetti.
- **HUD and voice.** A feed under the clock lists the last three knockouts
  ("NOVA BUMPED ECHO", "PIXEL SANK"). A local driver hears who bumped them
  out. **KNOCKOUT!**, **FINAL TWO!**, ring countdown ticks, **RING SUNK!**
  with a HUD shake, the ten-second call and the winner's name all play,
  using the core announcer and sounds.

Everything above is presentation. It reads only the synchronized round
state (positions, velocities, boost timers, ring level, the hit and
knockout counters), so guests on older builds play the same rounds.

### Graphics levels

Low keeps every gameplay cue. It drops the water glints, droplets, ring spray
and lamp halos, draws fewer sparks and the fill light, lights the car paint
per vertex without normal or metal maps, and samples a small uncompressed
copy of the car texture. A software renderer also uses small texture copies
for the cars and drivers at every level, because it decodes compressed
textures on every fetch. High skins Balanced's lighter driver mesh, since the
drivers are small on screen.

## Build and play locally

```sh
python3 tools/build.py --pack bumper_cars --dev-install
```

Launch Gizmo Jam, turn on Developer mode, and select **Bumper Cars**. Pick
**Play Solo** to face bots or **Host a Party** to play with friends. Developer
packs follow the download and consent flow in the [game pack guide](making-a-game.md).

## Assets

The pack includes a Meshy bumper-car model with seat-colour materials. The
original preview and refine tasks are recorded in the [Meshy task ledger](../tools/meshy_tasks.json).
The game copy uses 1K embedded textures. ElevenLabs generated the announcer,
impact, boost, ring warning, ring drop, and splash audio. The drivers are
the core robot (`scripts/runner_visual.gd`), and the knockout, countdown and
final-two calls use the core announcer and sounds. The plank dock, marquee
bulbs, pilings, string lights, water and effects are built in Godot.
