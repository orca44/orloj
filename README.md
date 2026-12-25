# Orloj

A macOS menu bar clock modelled on the [Prague Astronomical Clock](https://en.wikipedia.org/wiki/Prague_astronomical_clock) (1410). It shows the time by showing the sky.

<p align="center">
  <img src="docs/screenshots/menu-bar.png" width="460" alt="Orloj in a dark and a light menu bar: a small sky-coloured ring next to the date and time">
</p>

<p align="center">
  <img src="docs/screenshots/golden-hour.png" width="24%" alt="The Orloj panel in Dakar shortly before sunset, with the sun low on the right of the sky ring and clear weather">
  <img src="docs/screenshots/night.png" width="24%" alt="The Orloj panel in Prague at night, with stars, a nearly full moon and the sun below the horizon">
  <img src="docs/screenshots/months.png" width="24%" alt="The calendar's month view, with daylight bars under each month and a tooltip showing 16h 21m of daylight on June 15">
  <img src="docs/screenshots/settings.png" width="24%" alt="The settings sheet with a live menu bar preview, display chips, switches for weather, calendar, precise location and launch at login, and an About card">
</p>

## Features

- **Menu bar:** a small "sky iris" sits next to the date and time. Its ring is a 24-hour band coloured by the sun's real altitude where you are. A sun dot moves around the ring, and the centre shows the colour of the sky right now.
- **The dial:** click the menu bar item to open a full astronomical dial.
  - **Sun as the hour hand:** the sun moves around the sky ring with noon at the top and midnight at the bottom. Below the horizon it's drawn as a dark, eclipsed disc.
  - **Moon:** drawn in its real phase. It sits where the sun would be at the same height in the sky, so its position on the ring shows how high it is.
  - **Year band:** the inner band traces how long every day of the year is, with today marked on it.
  - **Seconds comet:** a small comet circles inside the dial once a minute.
  - **Light and stars:** the panel's ambient light follows the time of day, and stars come out at night.
- **Weather:** current conditions, temperature, and the day's high and low appear next to your location. If you time travel to any point in the next week, it shows the forecast for that hour.
- **Almanac:** sunrise, sunset, day length (and how it changed since yesterday), and the moon's phase, in one strip.
- **Calendar:** full and new moons are marked. Click the month name to pick a month: each month shows a bar for how long its days are, and hovering over one shows the daylight on the 15th. Click again to pick a year. Picking a date travels there.
- **Settings:** click the gear in the panel, or right-click the menu bar item and choose **Settings…**. A live preview shows your menu bar clock as you choose the weekday, date, seconds and 24-hour time. Switches turn weather, the calendar, precise location and launch at login on or off. Hiding the calendar shrinks the panel. **About** shows the version, links to this repository and its licence, and the credit for the weather data.
- **Quick menu:** right-click the menu bar item for the same options.

### Time travel

| Do this | To |
| --- | --- |
| Drag the sun around the dial | Move through the day |
| Scroll up or down | Move through days and watch the seasons change the ring |
| Scroll left or right | Move through hours |
| ← / → | Move one hour (hold ⌥ for 10 minutes) |
| ↑ / ↓ | Move one day |
| Return, `T`, or click the centre of the dial | Go back to now |
| Esc | Go back to now, or close the panel if you're already there |
| ⌘W / ⌘Q | Close the panel / quit |

## Install

Orloj isn't distributed as a prebuilt app yet, so you build it from source. You need macOS 14 or later and Xcode or the Command Line Tools (`xcode-select --install`).

```sh
git clone https://github.com/orca44/orloj.git
cd orloj
./build.sh --install   # builds Orloj.app, copies it to ~/Applications and opens it
```

`./build.sh` on its own builds `build/Orloj.app` without installing it. The build is signed ad hoc for your own Mac. It isn't sandboxed or notarized, so it isn't meant to be passed on to other people.

To start Orloj automatically, turn on **Launch at Login** in its settings.

### Moving Orloj to the right of the menu bar

Apps can't choose where their menu bar item sits; macOS ignores their requests. To move Orloj, hold ⌘ and drag it right until it stops. It can go as far as the system's Control Center and clock icons, which stay pinned to the far right. macOS remembers where you put it.

### Making the system clock smaller

macOS won't let you remove the built-in clock completely. To make it as small as it gets:

1. Open **System Settings → Control Center → Clock Options**.
2. Set the style to **Analog**.
3. Turn off the date and day of the week.

Orloj then becomes your main clock.

## Privacy

Orloj has no accounts, analytics, ads or tracking, and it stores its settings only on your Mac. Two features use the network, and you can turn both off.

| Feature | What leaves your Mac | Sent to | How to turn it off |
| --- | --- | --- | --- |
| Weather (on by default) | Coordinates rounded to 2 decimal places (about 1 km), your temperature unit, and your IP address, which any web request reveals | [Open-Meteo](https://open-meteo.com/en/terms). It keeps server logs, which may include coordinates, for up to 90 days and doesn't share them. | **Weather** in Settings |
| Precise Location (off by default) | Your location, to look up the name of the nearest town | Apple, through Core Location's reverse geocoder | **Precise Location** in Settings |

**Location.** By default, Orloj never asks for your location. Instead it uses the reference city for your time zone, from the system's `/usr/share/zoneinfo/zone.tab`. Sunrise and sunset are then roughly right, and Open-Meteo only learns which time zone you're in.

If you turn on **Precise Location**, macOS asks for permission once. Orloj asks for a location accurate to about 1 km and saves it, rounded to 2 decimal places, so it can start without asking again. Turning Precise Location off deletes the saved location and place name.

**Weather.** Weather refreshes about every 20 minutes while Orloj is running, and backs off for up to 30 minutes if Open-Meteo can't be reached. Responses aren't cached to disk. Units follow your region: °F in the US, °C elsewhere.

## Development

Orloj is a Swift package with no dependencies.

```sh
swift build            # debug build
swift run Orloj        # run it from the terminal
```

The binary can also render the panel to a PNG without launching the app. That's how the app icon and the screenshots above are made. Set `TZ` to show another city:

```sh
B=$(swift build -c release --show-bin-path)/Orloj
TZ=Africa/Dakar   $B --snapshot golden-hour.png --weather
TZ=Europe/Prague  $B --snapshot months.png --weather --calendar months --hover-month 6
TZ=Europe/Prague  $B --snapshot settings.png --weather --settings --no-calendar
TZ=Africa/Dakar   $B --orb menu-bar.png
$B --icon icon.png --at 2026-06-21T19:55
```

Other options: `--at YYYY-MM-DDTHH:MM`, `--lat`, `--lon` and `--name` for a custom place, `--travel <seconds>`, `--hover <minute of day>`, and `--calendar years`.

## Credits

- **Weather data:** [Open-Meteo.com](https://open-meteo.com), under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The app credits it under **Settings → About**. This includes the weather shown in the screenshots.
- **Sun position:** the equations behind NOAA's solar calculator.
- **Moon position and phase:** after Jean Meeus, *Astronomical Algorithms*.
- **Time-zone locations:** the IANA time zone database, which ships with macOS.
- **Symbols:** Apple's SF Symbols, drawn by the system at runtime. None are bundled with Orloj or used in its icon.

Orloj is an independent project. It isn't affiliated with the City of Prague, Apple, or Open-Meteo.

## License

[MIT](LICENSE) © 2026 orca44
