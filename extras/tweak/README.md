# LegacyTG Calls (SpringBoard tweak)

Shows an incoming Telegram call full screen over the lock screen and other apps
on a jailbroken iOS 6.0-12.5.7, and keeps LegacyTG connected so the call arrives.

The app keeps its one TDLib; the tweak never talks to Telegram. It does four
things from inside SpringBoard:

- holds a `BKSProcessAssertion` on the app's process, so iOS does not suspend it,
  and an IOKit `NoIdleSleepAssertion`, so the phone hears the socket with the
  screen off (the silent audio loop of Background Connection costs the same);
- starts the app behind the Home screen after a restart and when it is gone:
  after 5 s, then twice as long each time it dies within a minute, up to 15 min;
- draws the call in a window of its own. The app sends the colours, icons, words
  and photo of its call screen, so there is nothing to translate or restyle here;
- lets iOS 6 show the app's notifications when it is installed in `/Applications`.
  SpringBoard leaves such apps out of `-[SBPushStore allLocalNotificationEnabledBundleIDs]`
  and stores their notifications unseen. This needs no switch.

That method is the only one replaced. Private classes are found by name and asked whether they
answer, so there is one binary for every iOS.

The hold is asked for with reason 10004 (`finishTaskUnbounded`), one of the system
reasons SpringBoard is entitled to. A reason backboardd does not know takes it down,
and SpringBoard with it, so a mark file is written before the question and removed by
the answer. A mark found at start means the last question ended in a crash: the tweak
stops asking, and the app falls back to its silent loop. Turning Full-Screen Calls
off and on clears the mark.

`src/Core/Platform/TGTweakProtocol.h` is the contract with the app,
`TGTweakLink.m` the app's end of it, `src/App/TGTweakCalls.m` what is drawn.

## Build
```sh
make          # build/out/org.legacy.itg.tweak_<version>_iphoneos-arm.deb
```
`scripts/release.sh` builds it and puts it in the Cydia repo beside the app.

## Use
Install the package, restart SpringBoard, then in LegacyTG: Settings >
Notifications and Sounds > Full-Screen Calls. The switch is there only while the
tweak is loaded.

Accept opens the app, unlocking the phone. Behind a passcode the talk goes on
over the lock screen with End and Open; Open asks for the passcode.

## Limits
- arm64e (iPhone XS/XR) is not built: SpringBoard there loads arm64e only.
- Do Not Disturb silences the ring and the vibration; the call screen still shows.
  iOS 12 is asked through `DNDStateService` when a call comes; not yet run there.
- The call screen is upright only.
- Run on the iPod touch 4 with iOS 6.1.6 only. On iOS 7-12 the private calls were
  checked against the SDKs, not on a phone.

Check it without a caller, dev build: `itglegacy://fakecall/<user id>`, then
`fakecall/<user id>/callStateExchangingKeys` and `/callStateDiscarded`.
