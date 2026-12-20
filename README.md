# Disk Space

Disk Space shows free space on your Mac's startup disk, total CPU usage and RAM usage together. It runs on macOS 14 or later and includes a floating panel and two desktop widget sizes.

<img src="assets/disk-space.png" width="732" alt="Example panels with CPU and RAM usage below the disk meter. The meter is mint at 28.5 GB free, amber at 14.8 GB and red at 8.6 GB.">

## Use the app

Open **Disk Space** in Applications. Drag the panel to move it. Click the three dots or the drive icon in the menu bar to refresh the reading, hide the panel, change **Keep on Top**, or open Storage Settings.

The floating panel updates CPU and RAM about every two seconds. Hiding it pauses those readings. CPU shows the percentage of time all cores combined were busy during the last interval. The first reading takes two samples. RAM estimates the share of physical memory in use by apps, wired memory and compressed data. It excludes file caches and purgeable app memory.

To [add a desktop widget](https://support.apple.com/guide/mac-help/mchl52be5da5/mac), right-click the wallpaper, choose **Edit Widgets**, and search for **Disk Space**. Choose the small or medium size. If macOS dims desktop widgets, the warning text and triangle still show the disk's status.

Click **History** at the bottom of the floating panel or either desktop widget to open the seven-day charts for your Mac and optional VPS. Click anywhere else on a desktop widget to open the live panel.

## Monitor a Linux VPS over SSH

The floating panel and both desktop sizes can show your Mac and one Linux server together. The Mac keeps its disk warnings. The blue meter shows how much of the server's root filesystem is in use.

<img src="assets/vps.png" width="744" alt="Example Mac and VPS readings in the floating panel and the small and medium desktop widgets.">

Use the signed release on the Mac. Choose an SSH alias or a destination that already works from Terminal without a password prompt. Check the server's host key with your provider before trusting a new host. Replace `user@server.example` with that destination. You can append a port number if needed.

```sh
bash scripts/vps-sample.sh --install user@server.example
```

If you normally specify an identity with `ssh -i`, use the same option after `--install`.

```sh
bash scripts/vps-sample.sh --install -i "$HOME/.ssh/my_server" user@server.example
```

The command tests one reading, then installs a user script on your Mac in `~/Library/Application Scripts/local.diskspace.app.sampler/vps-sample.sh`. This replaces any previous sampler at that path. The script stores the destination, optional port and optional identity path. macOS OpenSSH checks the host key and reads the identity file. The Linux server only needs `sh`, `awk`, `df`, `sleep` and `/proc`. No server installation or T3 link is needed.

A sandboxed helper asks macOS to run the script. Quit and reopen Disk Space after initial setup and make sure **Monitor VPS** is checked in the drive menu. Uncheck it to stop polling and return to the Mac view. To change servers, run the command again with the new destination and choose **Refresh Now**. To troubleshoot, run the command without `--install` to see the SSH error or a line beginning with `v1`.

The app samples the server about every 10 seconds, even with the panel hidden. It reuses the SSH connection for up to 30 seconds between requests. A failed sample shows **Offline** and the app retries after 30 seconds. CPU is the share of all virtual CPU time spent working over a one-second interval. RAM is the share of `MemTotal` that Linux reports as unavailable. Disk space comes from `df -Pk /`.

Keep the Mac app running for VPS snapshots. At each refresh, the desktop widget reads the latest sample from the app's shared container. It marks samples older than 35 seconds offline. Both widget sizes show the snapshot time beside **History**. Debug builds can test the panel with a user script in `~/Library/Application Scripts/local.diskspace.monitor.sampler/`. Only signed release builds share readings with the desktop widgets.

## Mac disk warnings

| Free space | Display | Warning |
| --- | --- | --- |
| 20 GB or more | Mint | None |
| 10 GB to under 20 GB | Amber | Low space |
| Under 10 GB | Red | Almost full, plus a local notification if allowed |

Leave the app running for notifications. You can hide the panel and select **Open at Login** to keep monitoring after a restart. The app sends one notification when it detects less than 10 GB free. It clears the notification and resets the warning once free space reaches 10 GB.

The app checks disk space about once a minute and when the Mac wakes. The desktop widget requests a new reading after 15 minutes, or 5 minutes when space is low or unavailable. The app also requests an update when a threshold changes. [WidgetKit schedules the actual refresh](https://developer.apple.com/documentation/widgetkit/keeping-a-widget-up-to-date).

Disk Space reads the startup volume's available capacity without scanning files or counting space macOS might reclaim. It compares bytes before formatting the display. One GB is 1,000,000,000 bytes. An unavailable reading triggers a retry and leaves the warning state unchanged.

## Hardware history

Click **History** or choose **Hardware History…** from the menu (⌘Y). If you monitor a VPS, the window opens in **Both** with the Mac on the left and the VPS on the right. Choose **Mac** or **VPS** for a full-width view. Disk Space remembers your choice. Filtering only changes the display. Each machine keeps recording independently.

<img src="assets/history.png" width="900" alt="Example seven-day history with separate Mac and VPS columns for free disk space, memory and CPU.">

Each column shows the latest readings, the number of summaries saved in the last week and the last sample time. The charts share a time range. Each machine has its own disk and memory scales, thresholds and forecasts. A dot marks the first hour of data. Hours with no readings leave a gap.

- **Free disk space** shows hourly averages in GB. After at least 12 hours of readings, a dashed line projects the trend seven days ahead. A large download or cleanup can shift this estimate.
- **Memory** shows hourly averages and peaks. The Mac also reports swap and memory pressure. Shading marks hours with elevated pressure. The VPS reports used memory from Linux’s total and available RAM.
- **CPU** shows average and peak usage across all cores. The app samples the Mac once a minute and reuses the VPS readings it already collects over SSH. Peak values reflect the highest sample for each machine.

The app shows the current five-minute period as readings arrive. It saves completed summaries on the Mac and saves the partial period when you quit. Pausing VPS monitoring keeps the existing log. Offline periods add no VPS readings. History starts when monitoring begins and cannot reconstruct earlier activity. Turn on **Open at Login** to keep collecting after a restart.

**Show Logs** reveals the saved CSV files for the visible machines in Finder. The app keeps 30 days of summaries under `~/Library/Containers/local.diskspace.app/Data/Library/Application Support/Disk Space/`. The original `history.csv` contains Mac data. The optional `history-vps.csv` contains readings from the configured VPS. If you switch servers, archive that file while the app is closed before monitoring the new server. Debug builds use the `local.diskspace.monitor` container.

## Build and test

Use Xcode 16 or later. Open `Disk Space.xcodeproj` and run the **Disk Space** scheme for the floating panel. Debug and release builds use separate bundle identifiers.

Run the tests and build a signed local release from the project directory.

```sh
xcodebuild -project "Disk Space.xcodeproj" -scheme "Disk Space" \
  -configuration Debug -destination 'platform=macOS' -derivedDataPath .build/DerivedData test
./build.sh
```

The script uses a local Developer ID Application certificate, falling back to Apple Development if it finds no Developer ID certificate. You can set `SIGNING_IDENTITY` and `DEVELOPMENT_TEAM` to select another identity and team. The script verifies the signatures of the app, widget and sampler. It does not publish or notarize the app.

Quit any previous copy, then move `.build/DerivedData/Build/Products/Release/Disk Space.app` to `/Applications` and open it once. Use the system Applications folder for widget discovery. On the test Mac, macOS skipped the widget in `~/Applications`.
