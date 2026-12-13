# flutter_pi_weather_camera

Point the camera outdoors and place the BME680 in a ventilated, sheltered
location away from the Pi's heat. The app reads temperature, relative humidity
and pressure once a minute. **Read sensor** takes an extra reading.
Orange and blue traces show temperature and humidity over the available
history in the last 24 hours, with independent vertical scales.

**Weather photo** saves a PNG with a fresh measurement, local time and
the same graph. Select 5, 15 or 60 minutes to take photos automatically
while the app is running. Automatic photos default to off. Readings are
appended to `~/weather_camera/weather.csv` in UTC ISO 8601, °C, % RH and hPa
order. History reloads on startup. Photos and older CSV entries are kept.

## BME680 setup

Enable I²C on the Pi and give the app user access to `/dev/i2c-1`.
The defaults are bus 1 and address `0x76`. Set `PICAM_DEMO_I2C_BUS` or
`PICAM_DEMO_BME680_ADDRESS=0x77` for a different connection. A failed
sensor read is shown on screen and that photo is skipped.

The sensor worker uses [dart_periphery 0.9.22](https://pub.dev/packages/dart_periphery/versions/0.9.22).
Its BME680 driver decodes signed calibration coefficients and waits for
a fresh measurement. See the [BME680 example](https://github.com/pezi/dart_periphery/blob/main/example/i2c_bme680.dart).

## Deploy and run

Use 64-bit Raspberry Pi OS and follow the [dart_picam setup](../../README.md).
From the repository root with `flutterpi_tool` installed, run

```sh
tool/deploy.sh user@raspberry
PICAM_CPU=pi3 example/flutter_pi_weather_camera/deploy.sh user@raspberry
```

Omit `PICAM_CPU=pi3` for the default Pi 4 build. On the Pi run

```sh
cd ~/flutter_pi_weather_camera
./flutter-pi --release .
```

Set `PICAM_DEMO_CAMERA=1` for a second camera or `PICAM_DEMO_ROTATE=180` for
an upside-down mount. Set `PICAM_DEMO_DIR` to override the output folder.

## Camera self test

Run in the bundle directory with the camera available

```sh
PICAM_DEMO_DIR=/tmp/weather_camera PICAM_DEMO_SELFTEST=/tmp/weather_camera.png \
  ./flutter-pi --dummy-display --dummy-display-size 800,480 --release .
```

The test reads the attached BME680, advances the scheduled photo deadline,
takes a manual photo and reloads the separate `test_weather.csv` history.
See [picam_demo_kit](../picam_demo_kit) for the virtual touchscreen.
