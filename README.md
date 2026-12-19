# Disk Space

Disk Space shows how much room is left on your Mac's startup disk. It runs on macOS 14 or later and includes a floating panel and two WidgetKit sizes.

<img src="assets/disk-space.png" width="732" alt="Example readings. The panel is mint at 28.5 GB free, amber at 14.8 GB and red at 8.6 GB.">

## Use the app

Open **Disk Space** in Applications. Drag the panel to move it. Click the three dots or the drive icon in the menu bar to refresh the reading, hide the panel, change **Keep on Top**, or open Storage Settings.

To [add a desktop widget](https://support.apple.com/guide/mac-help/mchl52be5da5/mac), right-click the wallpaper, choose **Edit Widgets**, and search for **Disk Space**. Choose the small or medium size. Clicking a widget shows the floating panel. If macOS dims desktop widgets, the warning text and triangle still show the disk's status.

| Free space | Display | Warning |
| --- | --- | --- |
| 20 GB or more | Mint | None |
| 10 GB to under 20 GB | Amber | Low space |
| Under 10 GB | Red | Almost full, plus a local notification if allowed |

Leave the app running for notifications. You can hide the panel and select **Open at Login** to keep monitoring after a restart. The app sends one notification when it detects less than 10 GB free. It clears the notification and resets the warning once free space reaches 10 GB.

The app checks about once a minute and when the Mac wakes. The desktop widget requests a new reading after 15 minutes, or 5 minutes when space is low or unavailable. The app also requests an update when a threshold changes. [WidgetKit schedules the actual refresh](https://developer.apple.com/documentation/widgetkit/keeping-a-widget-up-to-date).

Disk Space reads the startup volume's available capacity without scanning files or counting space macOS might reclaim. It compares bytes before formatting the display. One GB is 1,000,000,000 bytes. An unavailable reading triggers a retry and leaves the warning state unchanged.

## Hardware history

Choose **Hardware History…** from the menu (⌘Y) to see the last 7 days of disk, memory and CPU use. The window shows:

- **Free disk space**, with a dashed line that extends this week's trend 7 days ahead, and an estimate of when the disk reaches the 20 GB warning and becomes full.
- **Memory**: memory in use, as Activity Monitor counts it (app, wired and compressed memory), its hourly peak, and swap. Shading marks hours when macOS reported elevated memory pressure.
- **CPU**: the share of all cores in use, as an hourly average and the busiest minute.

Each section gets a verdict: *Plenty of room*, *Keep an eye on it* or *Act soon*. Memory is rated mainly on memory pressure, because macOS keeps RAM full on purpose: a 5-minute period counts as high or critical if any minute in it was, and high pressure in 10% of periods, or critical pressure in 1%, suggests more memory would help. CPU is rated by how often the 5-minute average is above 80%. The disk forecast fits a straight line to the week's readings, so a single large download or cleanup moves it until newer readings outweigh it.

The app samples once a minute while it runs and saves a 5-minute summary to `~/Library/Containers/local.diskspace.app/Data/Library/Application Support/Disk Space/history.csv`. Debug builds use the `local.diskspace.monitor` container instead. It keeps 30 days of summaries, about 1 MB. **Show Log in Finder** opens the file, which you can import into Numbers or another spreadsheet. Nothing is recorded while the Mac sleeps or the app is closed, so turn on **Open at Login** to cover the whole week.

## Build and test

Use Xcode 16 or later. Open `Disk Space.xcodeproj` and run the **Disk Space** scheme for the floating panel. Debug and release builds use separate bundle identifiers.

Run the tests and build a signed local release from the project directory.

```sh
xcodebuild -project "Disk Space.xcodeproj" -scheme "Disk Space" \
  -configuration Debug -destination 'platform=macOS' -derivedDataPath .build/DerivedData test
./build.sh
```

The script uses a local Developer ID Application certificate, falling back to Apple Development if it finds no Developer ID certificate. You can set `SIGNING_IDENTITY` and `DEVELOPMENT_TEAM` to select another identity and team. The script verifies both signatures. It does not publish or notarize the app.

Quit any previous copy, then move `.build/DerivedData/Build/Products/Release/Disk Space.app` to `/Applications` and open it once. Use the system Applications folder for widget discovery. On the test Mac, macOS skipped the widget in `~/Applications`.
