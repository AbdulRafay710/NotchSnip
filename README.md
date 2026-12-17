<p align="center"><img src="docs/icon.png" width="96" height="96" alt=""></p>

<h1 align="center">NotchSnip</h1>

<p align="center">Screenshots, drawing and clipboard history in your Mac’s notch.<br>
<a href="https://abdulrafay710.github.io/NotchSnip/">Website</a> · <a href="https://abdulrafay710.github.io/NotchSnip/guide.html">User guide</a> · <a href="https://abdulrafay710.github.io/NotchSnip/privacy.html">Privacy</a></p>

![The Capture tab in the notch](docs/images/capture.jpg)

NotchSnip stays hidden until you point at the notch. Take a screenshot, draw on what you’re looking at, or find something you copied an hour ago.

## Features

- **Screenshots:** the entire screen, an area, a window or a menu, copied straight away. Crop them, mark them up, copy their text, or hide emails and phone numbers.
- **Drawing:** pens, shapes, a highlighter and a laser pointer, right on your screen or on a screenshot. Turn the screen into a whiteboard or a blackboard.
- **Clipboard history:** your last 30 copies, words and pictures, with search and pins.

![Drawing on a screenshot](docs/images/view.jpg)

## Install

Download the [latest release](https://github.com/AbdulRafay710/NotchSnip/releases/latest), open it, and drag NotchSnip to your Applications folder. Or use Homebrew:

```bash
brew install --cask AbdulRafay710/tap/NotchSnip
```

NotchSnip is free, for Macs with Apple silicon and macOS 15 or later. It isn’t notarized by Apple, so the first opening takes a few extra clicks. The [user guide](https://abdulrafay710.github.io/NotchSnip/guide.html#first-launch) shows how.

## Keyboard shortcuts

| Shortcut | Does |
|---|---|
| ⌃⌥3 | Screenshot of the entire screen |
| ⌃⌥4 | Screenshot of an area |
| ⌃⌥5 | Screenshot of a window or menu |
| ⌃⌥V | Clipboard history |

## Privacy

NotchSnip never goes online. It has no account and no tracking. Clipboard history is off until you turn it on, and it’s gone when you quit. What you pin or save stays on your Mac. [More about privacy](https://abdulrafay710.github.io/NotchSnip/privacy.html).

## Build it yourself

You need macOS 15 or later and Apple’s command line tools with Swift 6. Xcode isn’t needed.

```bash
./scripts/build-app.sh
```

```bash
./scripts/test.sh
```

The app ends up in `build/NotchSnip.app`.

## Licence

NotchSnip is free and open source under the [MIT License](LICENSE).

Mac and macOS are trademarks of Apple Inc., registered in the U.S. and other countries and regions. NotchSnip isn’t made or endorsed by Apple.
