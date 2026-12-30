# Installing NetMe on Android

[Versão em português](instalar-android.md)

The files are in [Releases](https://github.com/RocketBral/NetMe/releases/latest). They run on 64-bit devices (arm64).

| File | How to install | What changes |
|---|---|---|
| `NetMe-VERSION.apk` | Directly on the device | Comes without automatic detection |
| `NetMe-VERSION-com-deteccao.apk` | Over a cable, with a PC | Complete: logs what you watch in other apps by itself |

The second one needs the cable because detection uses notification access, and Google Play Protect [blocks installing from a file](https://developers.google.com/android/play-protect/warning-dev-guidance) for apps that ask for that access. "Com detecção" means "with detection".

Both update over earlier versions without erasing data. If you already use the complete one, don't install the other over it: that removes detection.

## Directly on the device

1. On the device, download `NetMe-VERSION.apk` and open the file.
2. If Android asks, allow installing from that source.
3. Tap **Install**.

## Over a cable, with a Windows PC

### 1. Prepare the PC (first time only)

1. Download [Platform-Tools for Windows](https://developer.android.com/tools/releases/platform-tools) from Google.
2. Right-click the downloaded file, choose **Extract All** and use the folder `C:\`. When it finishes, there should be a folder `C:\platform-tools` with the file `adb.exe` inside.
3. Also download `NetMe-VERSION-com-deteccao.apk` and leave it in the PC's **Downloads** folder.

### 2. Prepare the device (first time only)

1. Open **Settings > About phone** (or **About tablet**) **> Software information**.
2. Tap **Build number** 7 times, until it says developer mode is on.
3. Go back to Settings, open **Developer options** and turn on **USB debugging**.

These names are from Samsung devices. On other brands the path may differ.

### 3. Connect

1. Connect the device to the PC with a USB cable. Keep only one device connected.
2. Unlock the screen and tap **Allow** on the USB debugging prompt.

### 4. Check that the PC sees the device

1. On the PC, press the **Windows** key, type `powershell` and press **Enter**. A text window opens.
2. Copy the line below, paste it into that window with **Ctrl+V** and press **Enter**:

   ```powershell
   C:\platform-tools\adb.exe devices
   ```

3. The answer appears in the same window, right below. It should look like this, with your device's code:

   ```text
   List of devices attached
   ABC123XYZ       device
   ```

The word `device` next to the code means everything is fine.

### 5. Install

1. In the same window, paste this line, replacing `VERSION` with the number in the file name, and press **Enter**:

   ```powershell
   C:\platform-tools\adb.exe install -r "$HOME\Downloads\NetMe-VERSION-com-deteccao.apk"
   ```

2. Wait, without unplugging the cable. You don't need to open any file on the device.
3. When `Success` appears, NetMe is installed.

### 6. Turn on detection

1. On the device, open NetMe and go to **Settings > Preferences**.
2. Turn on **Detect automatically** and tap **Allow**.
3. On the Android screen that opens, enable NetMe.

Done. You can unplug the cable and turn off **USB debugging**.

## If something goes wrong

| What you see | What to do |
|---|---|
| `unauthorized` next to the code | Unlock the device, tap **Allow** on the prompt and repeat step 4 |
| No code in the list | Try another cable or USB port (some cables only charge) and check USB debugging |
| `more than one device/emulator` | Keep only one device connected |
| `adb.exe` is not recognized | Check that the folder really is `C:\platform-tools` |
| `failed to stat` or `No such file` | Check the file name and that it is in **Downloads** |
| `INSTALL_FAILED_UPDATE_INCOMPATIBLE` | The installed NetMe came from another build. Make a backup in **Settings > Backup and sync**, keep it off the device, uninstall and install again |
