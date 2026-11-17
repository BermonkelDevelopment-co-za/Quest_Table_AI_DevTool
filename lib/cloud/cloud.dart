import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:yaml/yaml.dart';

/// A card from the phone (the Merlin Merge Portal), waiting in the inbox.
class CloudCard {
  const CloudCard({
    required this.id,
    required this.title,
    this.text = '',
    this.photos = const [],
    this.createdAt,
    this.from,
  });

  final String id;
  final String title;
  final String text;

  /// Paths in the card-photos bucket.
  final List<String> photos;
  final DateTime? createdAt;

  /// Email of whoever added it (you, or a stakeholder).
  final String? from;

  static CloudCard fromRow(Map<String, dynamic> row) => CloudCard(
    id: '${row['id']}',
    title: '${row['title'] ?? ''}',
    text: '${row['text'] ?? ''}',
    photos: [
      for (final p in (row['photos'] as List?) ?? const [])
        if (p is String) p,
    ],
    createdAt: DateTime.tryParse('${row['created_at']}'),
    from: row['created_by_email'] as String?,
  );
}

/// The shared task cards in Supabase (see docs/supabase/merlin_portal.sql):
/// sign in with an emailed 6-digit code, read the phone inbox, move cards
/// onto a project's board.
abstract class Cloud extends ChangeNotifier {
  bool get signedIn;
  String? get email;

  /// Emails a 6-digit sign-in code (creates the account the first time).
  Future<void> sendCode(String email);
  Future<void> verifyCode(String email, String code);
  Future<void> signOut();

  /// Cards added on the phone that no board has taken yet.
  Future<List<CloudCard>> inbox();

  /// Marks [card] as taken by [project] (its folder name), in [column].
  Future<void> claim(
    CloudCard card, {
    required String project,
    required String column,
  });

  /// Deletes [card] and its photos.
  Future<void> delete(CloudCard card);

  Future<Uint8List> downloadPhoto(String path);
}

/// The Supabase connection details from config/cloud.yaml, or null when the
/// file has none (the cloud features then stay hidden).
({String url, String key})? parseCloudConfig(String yaml) {
  final doc = loadYaml(yaml);
  final supabase = doc is Map ? doc['supabase'] : null;
  if (supabase is! Map) return null;
  final url = supabase['url'];
  final key = supabase['publishable_key'];
  if (url is! String || key is! String || url.isEmpty || key.isEmpty) {
    return null;
  }
  return (url: url, key: key);
}

class SupabaseCloud extends Cloud {
  SupabaseCloud() {
    _client.auth.onAuthStateChange.listen((_) => notifyListeners());
  }

  static const table = 'board_cards';
  static const bucket = 'card-photos';
  static const inboxProject = 'inbox';

  SupabaseClient get _client => Supabase.instance.client;

  @override
  bool get signedIn => _client.auth.currentSession != null;

  @override
  String? get email => _client.auth.currentUser?.email;

  @override
  Future<void> sendCode(String email) =>
      _client.auth.signInWithOtp(email: email.trim(), shouldCreateUser: true);

  @override
  Future<void> verifyCode(String email, String code) async {
    await _client.auth.verifyOTP(
      email: email.trim(),
      token: code.trim(),
      type: OtpType.email,
    );
    notifyListeners();
  }

  @override
  Future<void> signOut() async {
    await _client.auth.signOut();
    notifyListeners();
  }

  @override
  Future<List<CloudCard>> inbox() async {
    final rows = await _client
        .from(table)
        .select()
        .eq('project', inboxProject)
        .order('created_at');
    return [for (final row in rows) CloudCard.fromRow(row)];
  }

  @override
  Future<void> claim(
    CloudCard card, {
    required String project,
    required String column,
  }) => _client
      .from(table)
      .update({'project': project, 'column': column})
      .eq('id', card.id);

  @override
  Future<void> delete(CloudCard card) async {
    if (card.photos.isNotEmpty) {
      await _client.storage.from(bucket).remove(card.photos);
    }
    await _client.from(table).delete().eq('id', card.id);
  }

  @override
  Future<Uint8List> downloadPhoto(String path) =>
      _client.storage.from(bucket).download(path);
}
