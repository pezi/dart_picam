// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

/// A photo of the slideshow.
class Photo {
  const Photo(this.asset, this.photographer, this.page);

  /// The asset, downloaded by `tool/fetch_photos.sh`.
  final String asset;

  /// Who took it.
  final String photographer;

  /// Its page on Unsplash.
  final String page;
}

/// The photos in the order of `tool/fetch_photos.sh`. All of them are from
/// Unsplash and free to use under the Unsplash License.
const List<Photo> photos = [
  Photo(
    'assets/photos/01.jpg',
    'Bailey Zindel',
    'https://unsplash.com/photos/NRQV-hBF10M',
  ),
  Photo(
    'assets/photos/02.jpg',
    'Pietro De Grandi',
    'https://unsplash.com/photos/T7K4aEPoGGk',
  ),
  Photo(
    'assets/photos/03.jpg',
    'Johannes Plenio',
    'https://unsplash.com/photos/RwHv7LgeC7s',
  ),
  Photo(
    'assets/photos/04.jpg',
    'Kalen Emsley',
    'https://unsplash.com/photos/Bkci_8qcdvQ',
  ),
  Photo(
    'assets/photos/05.jpg',
    'Mark Harpur',
    'https://unsplash.com/photos/K2s_YE031CA',
  ),
  Photo(
    'assets/photos/06.jpg',
    'pine watt',
    'https://unsplash.com/photos/2Hzmz15wGik',
  ),
  Photo(
    'assets/photos/07.jpg',
    'John Fowler',
    'https://unsplash.com/photos/03Pv2Ikm5Hk',
  ),
  Photo(
    'assets/photos/08.jpg',
    'Aniket Deole',
    'https://unsplash.com/photos/T-tOgjWZ0fQ',
  ),
  Photo(
    'assets/photos/09.jpg',
    'Ken Cheung',
    'https://unsplash.com/photos/KonWFWUaAuk',
  ),
  Photo(
    'assets/photos/10.jpg',
    'v2osk',
    'https://unsplash.com/photos/1Z2niiBPg5A',
  ),
];
