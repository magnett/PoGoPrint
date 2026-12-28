# PoGo Print

[Ελληνικά](README.el.md)

Print any photo on a Polaroid PoGo from the normal Print dialog of your Mac, and from your iPhone.

The PoGo is a 2008 pocket printer for 2x3" ZINK paper. Phones of its time sent it photos over Bluetooth, but
iPhones cannot, and a Mac does not list it as a printer. This menu bar app turns it into one.

<img src="docs/panel.png" width="298" alt="The PoGo Print panel: a drawing of the printer, Ready to print, and two checkboxes">

## What you need

- A Mac with macOS 13 or later
- A Polaroid PoGo printer. This was made and tested with a single printer, on macOS 27.

## Install

Download [PoGo-Print.zip](https://github.com/magnett/PoGoPrint/releases/latest/download/PoGo-Print.zip), open it and
move PoGo Print to your Applications folder. It is notarized by Apple.

Then:

1. Turn on the PoGo and open PoGo Print. Allow Bluetooth when macOS asks.
2. Click the icon in the menu bar. If your Mac has never used the PoGo, choose **Find the PoGo**.
3. Choose **Add to This Mac's Printers**.
4. Print from any app and pick **Polaroid PoGo**. A photo takes about 20 seconds.

## Print from an iPhone

Turn on **Allow Printing from the Network**. The PoGo then appears in the iPhone's Print screen while the Mac is
awake and on the same Wi-Fi. Anyone on that network can print on it, so it is off by default.

## Good to know

- Each job prints one sheet. Jobs with more pages or copies are refused, so a mistake cannot use up your paper.
- Photos fill the paper, so a little is cropped. White bars on two opposite sides are removed if each is up to 12%.
- **Test Mode**, in the Debug window, saves the photos in a folder instead of printing them.
- If the PoGo does not answer, check that it is on, close, and not connected to something else. If it is never
  found, check System Settings > Privacy & Security > Bluetooth.

To remove it, quit the app, delete it, and run `lpadmin -x PoGo`.

## How it works

The app runs `ippeveprinter`, the IPP printer that comes with macOS. For each job it calls `pogo`, a small tool that
turns the page into a 600x900 baseline JPEG of up to 300 KB and sends it with Bluetooth's OBEX Object Push.
To build it yourself, you need Xcode or its command line tools:

```
git clone https://github.com/magnett/PoGoPrint.git
cd PoGoPrint
./make-app --install
```

You can also use the tool by itself:

```
swift build -c release
.build/release/pogo prepare photo.jpg out    # shows what would print, uses no paper
.build/release/pogo search                   # looks for printers nearby
.build/release/pogo check                    # does the printer answer? sends nothing
.build/release/pogo print photo.jpg          # USES PAPER
```

`make-release` builds a version signed and notarized for other Macs.

## License

[MIT](LICENSE). This is a personal project, not affiliated with or endorsed by Polaroid or ZINK.
