# Returns Tracker

A fast, offline-first iOS app for logging, browsing, and analyzing part and item returns across four buckets (**Distribution Center**, **Kept in Store**, **Core**, and **Warranty**) and two conditions (**New** and **Used / Defective**).

Built with native **SwiftUI**, **SwiftData**, and **Swift Charts** for **iOS 17.0+** with zero third-party dependencies. All data is stored locally on your device.

## Requirements

- A Mac running **Xcode 15.0 or newer** (with the iOS 17+ SDK)
- An iPhone running **iOS 17.0 or newer**, or an iOS 17+ Simulator in Xcode
- A free or paid **Apple ID** (required only if installing on a physical iPhone)

## Running on Your iPhone or Simulator

1. **Open the project in Xcode**
   - Double-click `ReturnsTracker.xcodeproj` (or open it via **File → Open…** in Xcode).

2. **Configure signing (for a physical iPhone)**
   - Click the blue **ReturnsTracker** project icon at the top of the Project Navigator.
   - Select the **ReturnsTracker** target, then open the **Signing & Capabilities** tab.
   - Make sure **Automatically manage signing** is checked and select your personal Apple ID under **Team** (add your Apple ID first in **Xcode → Settings → Accounts** if it is not listed).
   - If Xcode reports that `com.personal.ReturnsTracker` is already taken, change **Bundle Identifier** to something unique (for example, `com.yourname.ReturnsTracker`).
   - Repeat for the **ReturnsTrackerTests** target if you plan to run tests on a physical device.

3. **Choose a destination and Run (`⌘R`)**
   - Connect your iPhone to your Mac via USB (with **Developer Mode** enabled on the iPhone under **Settings → Privacy & Security → Developer Mode**), or pick any **iOS 17+ Simulator** from the device menu in Xcode's toolbar.
   - Press **⌘R** (or click the **Run** button) to build and launch the app.

4. **Trust your developer certificate on iPhone (free Apple ID only)**
   - The first time you install the app with a free personal Apple ID, iOS will ask you to trust the profile before opening it.
   - On your iPhone, go to **Settings → General → VPN & Device Management**, tap your Apple ID under **Developer App**, and tap **Trust**.
   - Return to the Home Screen and open **Returns Tracker**.

## Running Unit Tests (`⌘U`)

1. Select the **ReturnsTracker** scheme and any iOS 17+ Simulator in Xcode's toolbar.
2. Press **⌘U** (or choose **Product → Test**).

The `ReturnsTrackerTests` target covers key normalization, repository deduplication/merging/deletion, insights aggregation, CSV export formatting, and log form draft state.

## Project Layout

- `ReturnsTracker/App/` — App entry point (`ReturnsTrackerApp.swift`) and 3-tab shell (`RootTabView.swift`)
- `ReturnsTracker/Models/` — SwiftData models (`ReturnItem`, `ReturnEntry`) and enums
- `ReturnsTracker/Services/` — Normalization, repository mutations, insights aggregation, and CSV export
- `ReturnsTracker/Views/` — Log, History, Insights, Item Detail, and shared UI components
- `ReturnsTracker/PreviewSupport/` — `#if DEBUG`-only in-memory sample data for Xcode Previews (never runs in production)
- `ReturnsTrackerTests/` — XCTest unit tests
