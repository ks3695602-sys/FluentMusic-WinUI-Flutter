/*
 *     Copyright (C) 2026 jaypakash sahu
 *
 *     FluentMusic is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 */

import 'package:flutter/foundation.dart';

/// What an editorial Top Picks card opens when tapped.
enum FeaturedAction {
  recap,
  newMusic,
  heavyRotation,
  discovery,
  energyMix,
  personalStation,
  artistStation,
}

/// An editorial card at the top of Home. The WinUI artwork carries its own
/// title and note badge, so the Flutter card is just the image with a rim.
@immutable
class FeaturedCard {
  const FeaturedCard({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.asset,
    required this.action,
    required this.query,
  });

  final String id;
  final String title;
  final String subtitle;
  final String asset;
  final FeaturedAction action;

  /// Search query used to fill the mix when the card is opened on Android.
  final String query;
}

const _topPickAssetRoot = 'assets/images/top_picks';

/// The same order and copy as `Assets/Cards/TopPicks` on Windows
/// (`Helpers/FeaturedCards.cs`).
const List<FeaturedCard> featuredCards = <FeaturedCard>[
  FeaturedCard(
    id: 'replay-26',
    title: "Replay '26",
    subtitle: 'Hit rewind on your albums',
    asset: '$_topPickAssetRoot/replay-26.jpg',
    action: FeaturedAction.recap,
    query: 'top hit songs 2026',
  ),
  FeaturedCard(
    id: 'new-music',
    title: 'New Music',
    subtitle: 'Fresh picks made for you',
    asset: '$_topPickAssetRoot/new-music.jpg',
    action: FeaturedAction.newMusic,
    query: 'new music releases 2026',
  ),
  FeaturedCard(
    id: 'heavy-rotation',
    title: 'Heavy Rotation',
    subtitle: 'The songs you keep coming back to',
    asset: '$_topPickAssetRoot/heavy-rotation.jpg',
    action: FeaturedAction.heavyRotation,
    query: 'most played songs',
  ),
  FeaturedCard(
    id: 'discovery-station',
    title: 'Discovery Station',
    subtitle: 'New sounds from what you play',
    asset: '$_topPickAssetRoot/discovery-station.jpg',
    action: FeaturedAction.discovery,
    query: 'new music discovery mix',
  ),
  FeaturedCard(
    id: 'your-station',
    title: 'Your Station',
    subtitle: 'Made for You',
    asset: '$_topPickAssetRoot/your-station.jpg',
    action: FeaturedAction.personalStation,
    query: 'made for you music mix',
  ),
  FeaturedCard(
    id: 'energy-mix',
    title: 'Energy',
    subtitle: 'Mood for You: high-voltage tracks',
    asset: '$_topPickAssetRoot/energy-mix.jpg',
    action: FeaturedAction.energyMix,
    query: 'high energy party songs',
  ),
  FeaturedCard(
    id: 'pritam-station',
    title: 'Pritam & Similar Artists',
    subtitle: 'Featuring Pritam',
    asset: '$_topPickAssetRoot/pritam-station.jpg',
    action: FeaturedAction.artistStation,
    query: 'Pritam hits',
  ),
];

/// A WinUI mood tile: square artwork with its name underneath.
@immutable
class MoodCard {
  const MoodCard({
    required this.id,
    required this.name,
    required this.asset,
    required this.query,
    required this.subtitle,
    required this.keywords,
  });

  final String id;
  final String name;
  final String asset;
  final String query;
  final String subtitle;
  final List<String> keywords;
}

const _moodAssetRoot = 'assets/images/moods';

/// Mirrors `MoodChips.All` in the Windows app.
const List<MoodCard> moodCards = <MoodCard>[
  MoodCard(
    id: 'energy',
    name: 'Energy',
    asset: '$_moodAssetRoot/energy.png',
    query: 'high energy party songs',
    subtitle: 'A little extra voltage',
    keywords: [
      'party',
      'dance',
      'beat',
      'drop',
      'fire',
      'energy',
      'rave',
      'club',
      'naach',
      'dhamaka',
      'power',
      'rock',
      'edm',
      'remix',
      'bass',
      'hype',
      'workout',
      'gym',
    ],
  ),
  MoodCard(
    id: 'relax',
    name: 'Relax',
    asset: '$_moodAssetRoot/relax.png',
    query: 'calm relaxing songs',
    subtitle: 'Slow down and breathe out',
    keywords: [
      'relax',
      'calm',
      'chill',
      'lofi',
      'lo-fi',
      'sleep',
      'peace',
      'soft',
      'slow',
      'acoustic',
      'ambient',
      'dream',
      'breeze',
      'ocean',
      'rain',
      'night',
      'sukoon',
      'aaram',
    ],
  ),
  MoodCard(
    id: 'feeling-blue',
    name: 'Feeling Blue',
    asset: '$_moodAssetRoot/feeling-blue.png',
    query: 'sad emotional songs',
    subtitle: 'For the quiet, grey days',
    keywords: [
      'sad',
      'blue',
      'cry',
      'tears',
      'lonely',
      'alone',
      'broken',
      'miss',
      'yaad',
      'judai',
      'dard',
      'tanha',
      'regret',
      'sorry',
      'hurt',
      'pain',
      'lost',
      'rain',
    ],
  ),
  MoodCard(
    id: 'feel-good',
    name: 'Feel Good',
    asset: '$_moodAssetRoot/feel-good.png',
    query: 'happy feel good songs',
    subtitle: 'Sunshine in your headphones',
    keywords: [
      'happy',
      'good',
      'smile',
      'sun',
      'shine',
      'love',
      'pyaar',
      'khushi',
      'mast',
      'fun',
      'joy',
      'summer',
      'holiday',
      'golden',
      'feel',
    ],
  ),
  MoodCard(
    id: 'focus',
    name: 'Focus',
    asset: '$_moodAssetRoot/focus.png',
    query: 'focus instrumental study music',
    subtitle: 'Instrumentals that stay out of the way',
    keywords: [
      'focus',
      'study',
      'lofi',
      'lo-fi',
      'instrumental',
      'piano',
      'ambient',
      'chill',
      'calm',
      'soft',
      'sleep',
      'dream',
      'meditation',
      'peace',
      'acoustic',
      'theme',
      'ost',
      'soundtrack',
    ],
  ),
  MoodCard(
    id: 'heartbreak',
    name: 'Heartbreak',
    asset: '$_moodAssetRoot/heartbreak.png',
    query: 'heartbreak breakup songs',
    subtitle: 'When the song says it for you',
    keywords: [
      'heart',
      'break',
      'love',
      'pyaar',
      'ishq',
      'dil',
      'bewafa',
      'judai',
      'yaad',
      'sad',
      'tears',
      'miss',
      'alone',
      'pain',
      'dard',
      'broken',
      'goodbye',
      'without',
    ],
  ),
  MoodCard(
    id: 'on-repeat',
    name: 'On Repeat',
    asset: '$_moodAssetRoot/on-repeat.png',
    query: 'most played hit songs',
    subtitle: 'The ones you never skip',
    keywords: [],
  ),
];
