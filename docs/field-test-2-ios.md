# Field Test 2: Second iOS Build

**Date:** 02/12
**Platform:** iOS
**Build:** Second build of Ghost Runner

## Purpose

This was the second field test of the app on iOS, and the first to use it in a real, hard run. It checked three things:

1. **Audio:** are the volume levels right, and does the audio make the ghost feel present?
2. **Saving and loading runs:** are runs saved after a race and loaded back correctly on iOS?
3. **Effectiveness:** does racing the ghost actually help during a real run?

## Setup

- **Route:** my local 5 km route, uploaded as a GPX file.
- **Ghost pace:** 05:30 /km (set pace, moderately challenging for me), to test how effective the app is as a motivator.

## Results

Overall, the field test was successful.

| Area | Result | Notes |
|------|--------|-------|
| Audio | Pass | All audio was audible and effective. The voice status updates were particularly useful. |
| Saving and loading | Pass | Worked as intended on iOS. |
| Effectiveness | Pass | The ghost was an effective motivator: I beat it, running my best 5 km in 4 months (05:24 /km). |

## Next steps

### Fixes

1. **Consistent back buttons:** most pages use the chevron arrow in the top left to go back, but viewing a run attempt uses a Back button at the bottom centre. Use one style throughout.
2. **Finish sound:** there is no audio cue when the run finishes. Add one, so it is obvious when the run is over.

### Proposed Features

1. **Audio settings:** let users adjust the in-app volume of each sound effect.
2. **Custom ghost audio:** let users upload their own ghost sound, as a fun extra.
3. **Easier run import:** today users must download the GPX from Strava on a laptop and then save it to their phone. Find an easier way to import runs; if no other pipeline is viable, at minimum add a set of instructions.
