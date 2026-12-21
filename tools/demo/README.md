# Try the app on an emulated phone

A local server with made-up data, and the app on an Android emulator. Nothing
here touches the live server, and the data resets on every start.

## Once

```bash
sdkmanager "emulator" "system-images;android-36;google_apis;x86_64"
avdmanager create avd -n ecocharge -k "system-images;android-36;google_apis;x86_64" -d pixel_7
(cd frontend && flutter build apk --profile --dart-define=API_BASE_URL=http://10.0.2.2:4999)
tools/demo/start.sh   # then, in another terminal:
adb install -r frontend/build/app/outputs/flutter-apk/app-profile.apk
```

Maps need `MAPS_API_KEY` in `frontend/android/secrets.properties`.

## Every time

```bash
tools/demo/start.sh
```

Sign in with `9812345678` (owner) or `9810000002` (manager). The code is shown
on the screen. Adding money does not work: the demo has no Razorpay keys.
