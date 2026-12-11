# Orloj

A menu bar clock modelled on the Prague Astronomical Clock (1410). It shows the time by showing the sky.

- **Menu bar:** a small "sky iris" sits next to the date and time. Its ring is a 24-hour band coloured by the sun's real altitude where you are. A sun dot moves around the ring, and the centre shows the colour of the sky right now.
- **Click it:** a full astronomical dial opens.
  - **Sun as the hour hand:** the sun moves around the sky ring with noon at the top and midnight at the bottom. Below the horizon it's drawn as a dark, eclipsed disc.
  - **Moon:** drawn in its real phase. It sits where the sun would be at the same height in the sky, so its position on the ring shows how high it is.
  - **Year band:** the inner band traces how long every day of the year is, with today marked on it.
  - **Seconds comet:** a small comet circles inside the dial once a minute.
  - **Light and stars:** the panel's ambient light follows the time of day, and stars come out at night.
- **Time travel:**
  - Drag the sun around the dial to move through the day.
  - Scroll vertically to move through days and watch the seasons change the ring. Scroll horizontally to move through hours.
  - Arrow keys: ←/→ move one hour (hold ⌥ for 10 minutes), ↑/↓ move one day.
  - Return, `T`, or a tap on the centre of the dial goes back to now. Esc closes the panel.
- **Weather:** current conditions, temperature, and the day's high and low appear next to your location. If you time travel to any point in the next week, it shows the forecast for that hour.
- **Almanac:** sunrise, sunset, day length (and how it changed since yesterday), and the moon's phase, in one strip.
- **Calendar:** full and new moons are marked. Click the month name to pick a month; each month shows a bar for how long its days are, and hovering over a month shows the exact daylight hours on the 15th. Click the year to pick a year. Picking a date travels there.
- **Settings:** click the gear in the panel (or right-click the menu bar item → Settings…). A sheet slides up with a live preview of your menu bar clock, chips for weekday, date, seconds and 24-hour time, and switches for weather, the calendar, precise location and launch at login. Hiding the calendar shrinks the panel. Esc or Done closes it.
- **Right-click** the menu bar item for the same options as a quick menu.

## Build

```sh
./build.sh            # builds build/Orloj.app
./build.sh --install  # also copies it to ~/Applications and launches it
```

Requires macOS 14 or later and the Swift toolchain (Xcode or the Command Line Tools).

`build.sh` makes a local development build: it is signed ad hoc and isn't sandboxed, so it can't be shared or uploaded to the App Store as it is.

## Privacy

Orloj has no accounts, analytics, ads or tracking. It stores your settings only on your Mac. Two features use the network, and you can turn both off.

| Feature | What leaves your Mac | Sent to | How to turn it off |
| --- | --- | --- | --- |
| Weather | Coordinates rounded to 2 decimal places (about 1 km), your temperature unit, and your IP address, which any web request reveals | [Open-Meteo](https://open-meteo.com/en/terms). It keeps server logs, which may include coordinates, for up to 90 days and doesn't share them. | **Show Weather** |
| Precise Location (off by default) | Your location, to look up the name of the nearest town | Apple, through Core Location's reverse geocoder | **Use Precise Location** |

**Location.** By default, Orloj never asks for your location. Instead it uses the reference city for your time zone, from the system's `/usr/share/zoneinfo/zone.tab`. Sunrise and sunset are then roughly right, and Open-Meteo only learns which time zone you're in.

If you turn on **Use Precise Location**, macOS asks for permission once. Orloj requests location at roughly 1 km accuracy and saves the latest coordinates in its preferences, so it can start up without asking again.

**Weather.** Weather refreshes about every 20 minutes while Orloj is running. Units follow your region: °F in the US, °C elsewhere.

## Credits

- **Weather data:** [Open-Meteo.com](https://open-meteo.com), under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
- **Sun position:** NOAA solar calculator equations.
- **Moon position and phase:** Jean Meeus, *Astronomical Algorithms*.
- **Time-zone locations:** the IANA time zone database, which ships with macOS.

## Moving Orloj to the right of the menu bar

Apps can't choose where their menu bar item sits; macOS ignores their requests. To move Orloj, hold ⌘ and drag it right until it stops. It can go as far as the system's Control Center and clock icons, which stay pinned to the far right. Because Orloj saves its item under a fixed name, macOS keeps it where you put it after restarts.

## Making the system clock smaller

macOS won't let you remove the built-in clock completely. To make it as small as it gets:

1. Open **System Settings → Control Center → Clock Options**.
2. Set the style to **Analog**.
3. Turn off the date and day of the week.

Orloj then becomes your main clock.
