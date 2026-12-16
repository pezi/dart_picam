# 33 Kamera-Apps für den Raspberry Pi

Mit [dart_picam](../README.md) und flutter-pi laufen diese Apps direkt auf dem Raspberry Pi, ohne grafische Desktop-Umgebung. Die verlinkten App-Namen führen jeweils zur englischen Anleitung mit Quellcode, Voraussetzungen und Tipps für den Aufbau.

| Bereich | Beispiele |
|---|---|
| [Fotografie und Video](#fotografie-und-video) | Fotobox, Zeitraffer, Trickfilm |
| [Lesen, Scannen und Messen](#lesen-scannen-und-messen) | Leselupe, Negativscanner, Paketvermessung |
| [Bilderkennung und Beobachtung](#bilderkennung-und-beobachtung) | Haustiere, Pflanzenwachstum, analoge Messgeräte |
| [Kreative Kameraeffekte](#kreative-kameraeffekte) | Lichtmalerei, Kaleidoskop, Sternspuren |
| [Bewegung und Sport](#bewegung-und-sport) | Trainingsbegleitung, zeitversetzter Spiegel, Zielfoto |
| [Netzwerk und Sensoren](#netzwerk-und-sensoren) | IP-Kamera, Videotürklingel, Wetterkamera |

## Fotografie und Video

### [Kamera für Fotos und Videos](flutter_pi_camera/README.md)

Die Kamera zeigt ein Livebild und nimmt auf Knopfdruck Fotos oder Videos auf. Helligkeit, Graustufen und Spiegelung lassen sich direkt am Bildschirm einstellen. Wer eine eigene Kamera-App entwickelt, kann die Vorschau als Flutter-Widget übernehmen.

### [Kamerasteuerung mit Live-Histogramm](flutter_pi_camera_controls/README.md)

Wie verändert sich das Bild, wenn die Belichtungszeit kürzer wird? Mit den Schiebereglern lassen sich Belichtung, Verstärkung, Weißabgleich und Schärfe ausprobieren. Das Histogramm zeigt dabei, wie sich die Helligkeitswerte im Bild verteilen.

### [Fotobox](flutter_pi_photobooth/README.md)

Gäste wählen auf dem Touchscreen einen von fünf Bildstilen und starten den Countdown. Die Fotobox erstellt ein Einzelbild oder eine Collage aus vier Aufnahmen. Auf Wunsch lässt sich das Ergebnis direkt per E-Mail verschicken.

### [Diashow mit Gestensteuerung](flutter_pi_slideshow/README.md)

Eine Handbewegung vor der Kamera genügt, um durch die Bilder zu blättern. Ein Wisch nach links zeigt das nächste Foto, ein Wisch nach rechts das vorherige. So lässt sich eine Präsentation auch aus etwas Abstand steuern.

### [Zeitrafferkamera](flutter_pi_timelapse/README.md)

Die Kamera nimmt alle ein bis 60 Sekunden ein Foto auf und setzt die Bilder zu einem AVI-Film zusammen. Schon vor dem Start zeigt die App, wie lange die Aufnahme dauert und wie lang der fertige Film wird. Damit lässt sich etwa ein Sonnenuntergang auf wenige Sekunden verkürzen.

### [Trickfilmstudio](flutter_pi_stop_motion/README.md)

Für einen Stop-Motion-Film bewegt man die Figuren zwischen zwei Aufnahmen ein kleines Stück. Das vorherige Bild liegt halbtransparent über dem Livebild und hilft beim Ausrichten. Die fertige Szene lässt sich in verschiedenen Geschwindigkeiten abspielen und als AVI-Datei speichern.

### [Bewegungskamera](flutter_pi_motion_camera/README.md)

Sobald sich am Futterhäuschen etwas bewegt, startet die Kamera eine H.264-Aufnahme. Kehrt Ruhe ein, endet der Clip. Die Empfindlichkeit lässt sich an die Szene anpassen. Eine Übersicht mit Vorschaubildern, Uhrzeit und Dauer hilft beim Wiederfinden der Aufnahmen.

## Lesen, Scannen und Messen

### [Dokumentenscanner](flutter_pi_scanner/README.md)

Die App erkennt die Ränder eines Blattes, schneidet die Seite aus und korrigiert die Perspektive. Selbst schräg fotografierte Belege lassen sich so gerade ausrichten und in Farbe, Graustufen oder Schwarz-Weiß als JPEG speichern.

### [QR-Code- und Barcode-Leser](flutter_pi_code_reader/README.md)

Hält man einen Code vor die Kamera, markiert die App ihn im Livebild und zeigt den Inhalt übersichtlich an. Bei einem WLAN-Code erscheinen etwa Netzwerkname, Verschlüsselung und Kennwort. Auch Webadressen, Kontaktdaten und Produktnummern lassen sich auslesen.

### [Digitalmikroskop](flutter_pi_microscope/README.md)

Mit einer Nahlinse und bis zu achtfachem Digitalzoom lassen sich Lötstellen, Leiterbahnen oder kleine Bauteile untersuchen. Im Standbild kann man nach der Kalibrierung mit einem Lineal Abstände in Millimetern messen, Stellen nummerieren und das Bild mit allen Markierungen speichern.

### [Elektronische Leselupe](flutter_pi_magnifier/README.md)

Die Leselupe vergrößert Kleingedrucktes auf Verpackungen, in Büchern oder auf Beipackzetteln bis zu achtfach. Mehr Kontrast und umgekehrte Farben erleichtern das Lesen. Eine verschiebbare Lesehilfe hebt die aktuelle Zeile hervor.

### [Negativscanner](flutter_pi_negative_scanner/README.md)

Ein gleichmäßig hinterleuchtetes Filmnegativ erscheint auf dem Bildschirm als Positiv. Ein Fingertipp auf den unbelichteten Filmrand hilft, die Eigenfarbe des Films auszugleichen. Anschließend lässt sich die Belichtung anpassen und das Foto in voller Auflösung als JPEG speichern.

### [Paketvermessung](flutter_pi_parcel_measure/README.md)

Ein Blatt im Format A4, A5 oder A6 dient als Maßstab. Danach ermittelt die Kamera von oben Länge und Breite einer flachen, rechteckigen Sendung. Für ein möglichst genaues Ergebnis müssen das Referenzblatt und die gemessene Oberfläche auf derselben Höhe liegen.

### [Farbmessung per Fingertipp](flutter_pi_colour_inspector/README.md)

Ein Fingertipp auf das Kamerabild zeigt den Farbnamen, die RGB-, HEX- und HSV-Werte sowie die Komplementärfarbe. Wer beispielsweise zwei Stoffmuster vergleicht, kann mehrere benachbarte Pixel mitteln, um den Einfluss von Bildrauschen zu verringern.

## Bilderkennung und Beobachtung

### [Gesichter im Livebild](flutter_pi_face_detection/README.md)

OpenCV markiert Gesichter mit einem Rahmen und kennzeichnet Augen, Nase und Mundwinkel. Die App zeigt für jeden Treffer einen Erkennungswert an. Damit lässt sich testen, wie sich Abstand und Beleuchtung auf die Erkennung auswirken. Die App bestimmt keine Identitäten.

### [Objekterkennung](flutter_pi_object_detection/README.md)

Der Raspberry Pi erkennt Alltagsgegenstände direkt im Kamerabild und blendet Rahmen, Bezeichnungen und Erkennungswerte ein. Mit einem einstellbaren Schwellenwert lassen sich unsichere Treffer ausblenden. Ein Standbild hilft, die Ergebnisse in Ruhe zu prüfen.

### [Haustierbeobachtung](flutter_pi_pet_monitor/README.md)

Wann war die Katze zuletzt am Schlafplatz? Die App erkennt Katzen und Hunde und hält fest, wann sie ins Bild kommen, sich bewegen oder wieder verschwinden. Die Zeitleiste basiert auf einem lokalen Textprotokoll. Mehrere Tiere derselben Art werden gemeinsam erfasst.

### [Pflanzenwachstum](flutter_pi_plant_monitor/README.md)

Eine fest montierte Kamera erfasst von oben, welchen Anteil des Bildes die Blätter bedecken und wie sich ihre Farbe verändert. Stündliche oder tägliche Messungen machen die Entwicklung im Diagramm sichtbar. Bei gleichbleibendem Licht und Bildausschnitt lassen sich die Werte über Wochen vergleichen.

### [Analoge Messgeräte ablesen](flutter_pi_gauge_reader/README.md)

Mit drei Fingertipps markiert man Drehpunkt, Skalenanfang und Skalenende eines Zeigerinstruments. Die App folgt dem Zeiger, zeigt den Messwert an und zeichnet den Verlauf als Diagramm und CSV-Datei auf. Das funktioniert bei gleichmäßig geteilten Rundskalen, etwa an einem Thermometer oder Manometer.

### [Optische Qualitätskontrolle](flutter_pi_quality_inspection/README.md)

Ein einwandfreies Werkstück dient als Vorlage. Legt man das nächste Teil an dieselbe Position, markiert die App abweichende Bildbereiche rot. So fallen etwa fehlende oder versetzte Bauteile auf einer Platine auf. Auch Schatten und kleine Verschiebungen können Markierungen auslösen.

## Kreative Kameraeffekte

### [Lichtmalerei](flutter_pi_light_painting/README.md)

Mit einer Taschenlampe lassen sich im abgedunkelten Raum Buchstaben und Figuren in die Luft zeichnen. Die Kamera sammelt die hellsten Bildpunkte und zeigt die entstehenden Lichtspuren sofort an. Die Spuren bleiben stehen oder verblassen in zwei wählbaren Geschwindigkeiten.

### [Retro-Kamera](flutter_pi_retro_camera/README.md)

Vier Bildstile verwandeln die Liveansicht in eine gerasterte Vierfarbgrafik, Pixelkunst, ein Schwarz-Weiß-Bild oder einen warm getönten Fotoabzug. Die Größe der Pixelblöcke lässt sich einstellen. Das fertige Motiv kann als PNG gespeichert werden.

### [Kaleidoskop](flutter_pi_kaleidoscope/README.md)

Die App spiegelt einen Ausschnitt des Kamerabildes in vier, sechs, acht oder zwölf Segmenten. Ein Fingertipp verschiebt den Ausgangspunkt des Musters. Durch Drehen des Ausschnitts entstehen aus demselben Motiv immer neue symmetrische Bilder.

### [Greenscreen-Studio](flutter_pi_green_screen/README.md)

Ein grüner oder blauer Hintergrund wird im Livebild durch ein Foto, einen Sonnenuntergang oder einen Sternenhimmel ersetzt. Auch ein zuvor mit der Kamera aufgenommener Raum kann als Kulisse dienen. Die Stärke des Effekts lässt sich an die Beleuchtung anpassen.

### [Zeichnen in der Luft](flutter_pi_air_drawing/README.md)

Die Kamera folgt der farbigen Spitze eines Stifts oder einer Fingerkappe. Nach einem Fingertipp auf die Spitze zeichnet die App ihre Bewegung als Linie über das Livebild. Zwischen zwei Strichen kann man den Stift absetzen, die Farbe wechseln oder den letzten Strich rückgängig machen.

### [Sternspurenkamera](flutter_pi_star_trails/README.md)

Die Kamera kombiniert die hellsten Bildpunkte vieler Nachtaufnahmen zu einem Sternspurenbild. Belichtungszeit, Sensorverstärkung und Aufnahmedauer sind einstellbar. Während der Aufnahme zeigt die App das entstehende Bild, die verstrichene Zeit und die Anzahl der verarbeiteten Bilder.

## Bewegung und Sport

### [Trainingsbegleitung](flutter_pi_exercise_coach/README.md)

Die App blendet Gelenkpunkte und Verbindungslinien über das Livebild einer Person ein. Bei Kniebeugen verfolgt sie den Kniewinkel, bei Bizepscurls den Ellenbogenwinkel. Anhand der Beugung und Streckung zählt sie die Wiederholungen und zeigt die aktuelle Bewegungsphase an.

### [Zeitversetzter Spiegel](flutter_pi_delayed_mirror/README.md)

Die Kamera zeigt Bewegungen mit einer Verzögerung von einer, drei, fünf oder sieben Sekunden. So kann man eine Tanzfigur ausführen und gleich danach am Bildschirm ansehen. Die horizontale Spiegelung lässt sich ein- und ausschalten.

### [Zielfotokamera](flutter_pi_photo_finish/README.md)

Die seitlich aufgestellte Kamera erfasst aus jedem Bild einen schmalen Streifen an der Ziellinie. Nebeneinandergesetzt zeigen die Streifen von links nach rechts, wer wann die Linie überquert hat. Ein Fingertipp zeigt die Zeit seit Aufnahmebeginn. Die zeitliche Auflösung hängt von der Bildrate ab.

## Netzwerk und Sensoren

### [IP-Kamera](flutter_pi_ip_camera/README.md)

Die IP-Kamera überträgt das Livebild als MJPEG-Stream an den Browser. Nach der Anmeldung lassen sich Helligkeit, Kontrast und Farbsättigung einstellen und einzelne Bilder als JPEG herunterladen. Für den Zugriff im Heimnetz genügt ein Browser auf dem Smartphone oder Computer.

### [Videotürklingel](flutter_pi_video_doorbell/README.md)

Ein Klingeltaster am GPIO-Anschluss oder eine Berührung des Displays löst ein Foto aus. Die App zeigt das Livebild und speichert Besucherfotos in einer lokalen Galerie. Auf Wunsch meldet sie das Klingeln per Webhook und übermittelt dabei Uhrzeit und Dateinamen. Das Foto bleibt auf dem Raspberry Pi.

### [3D-Drucker im Blick](flutter_pi_printer_monitor/README.md)

Während des Drucks lässt sich das Druckbett im Browser beobachten. Die Kamera fotografiert den Fortschritt in Abständen von einer Sekunde bis zu fünf Minuten. Zum Schluss setzt die App die Aufnahmen zu einem AVI-Zeitraffer zusammen.

### [Wetterkamera](flutter_pi_weather_camera/README.md)

Die Wetterkamera kombiniert Außenaufnahmen mit Temperatur, relativer Luftfeuchtigkeit und Luftdruck vom BME680-Sensor. Ein Diagramm zeigt den Verlauf von Temperatur und Luftfeuchtigkeit über die letzten 24 Stunden. Auf Wunsch speichert die App alle 5, 15 oder 60 Minuten ein Wetterfoto mit Messwerten und Uhrzeit.
