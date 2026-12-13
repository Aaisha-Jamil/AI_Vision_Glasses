import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'api_config.dart';
import 'auth_session_store.dart';

class NotesService {
  static final NotesService _instance = NotesService._internal();
  factory NotesService() => _instance;
  NotesService._internal();

  final ApiConfig _config = ApiConfig();

  /// Requests the backend Python synthesis engine to generate academic lecture notes
  /// from the audio chunks and board snapshots of [sessionId].
  Future<Map<String, dynamic>> generateNotes({
    required String sessionId,
    String? userId,
    Map<String, dynamic>? sessionData,
  }) async {
    try {
      final uri = _config.endpoint('/api/v1/notes/generate');
      final payload = {
        'session_id': sessionId,
        'user_id': userId ?? 'default_user',
        'session_data': ?sessionData,
      };

      final response = await http
          .post(
            uri,
            // the backend takes the owner from the token (user_id above is ignored)
            headers: await AuthSessionStore.authHeaders({'Content-Type': 'application/json'}),
            body: jsonEncode(payload),
          )
          // Gemini took ~4 min in tests; 45 s made the app always fall back to local notes
          .timeout(const Duration(minutes: 5));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return data;
      }
      var detail = 'HTTP ${response.statusCode}';
      try {
        detail = (jsonDecode(response.body) as Map<String, dynamic>)['detail']?.toString() ?? detail;
      } catch (_) {}
      return {'status': 'error', 'message': detail};
    } on TimeoutException {
      return {
        'status': 'offline',
        'message': 'The server took more than 5 minutes to answer. Please try again.',
      };
    } catch (e) {
      return {
        'status': 'offline',
        'message': 'Backend server offline or unreachable. Check the server URL and Wi-Fi.',
      };
    }
  }

  /// Fetches an existing generated note for [sessionId] from the server.
  Future<Map<String, dynamic>?> fetchSessionNote(String sessionId) async {
    try {
      final uri = _config.endpoint('/api/v1/notes/session/$sessionId');
      final response = await http
          .get(uri, headers: await AuthSessionStore.authHeaders())
          .timeout(const Duration(seconds: 6));
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
    } catch (_) {}
    return null;
  }

  /// Deletes a generated note through the backend, which removes its .docx from
  /// Storage as well as the database row. Returns null on success, else an error
  /// message. `offline` is true when the backend could not be reached at all.
  Future<({String? error, bool offline})> deleteNote(String noteId) async {
    try {
      final uri = _config.endpoint('/api/v1/notes/by-id/${Uri.encodeComponent(noteId)}');
      final response = await http
          .delete(uri, headers: await AuthSessionStore.authHeaders())
          .timeout(const Duration(seconds: 20));
      if (response.statusCode == 200) return (error: null, offline: false);
      var detail = 'HTTP ${response.statusCode}';
      try {
        detail = (jsonDecode(response.body) as Map<String, dynamic>)['detail']?.toString() ?? detail;
      } catch (_) {}
      return (error: detail, offline: false);
    } catch (_) {
      return (error: 'Backend server offline or unreachable.', offline: true);
    }
  }

  /// Asks the backend for a short-lived signed link to the session's .docx (Supabase
  /// Storage). Returns (url, null) or (null, error message for the user).
  /// A fresh link is requested on every download: links expire after a few minutes.
  Future<(String?, String?)> fetchDocxLink(String sessionId) async {
    try {
      final uri = _config.endpoint('/api/v1/notes/${Uri.encodeComponent(sessionId)}/docx-link');
      final response = await http
          .get(uri, headers: await AuthSessionStore.authHeaders())
          // the first download of a note whose upload failed rebuilds the .docx
          .timeout(const Duration(seconds: 60));
      if (response.statusCode == 200) {
        final url = (jsonDecode(response.body) as Map<String, dynamic>)['url'] as String?;
        if (url != null && url.isNotEmpty) return (url, null);
      }
      var detail = 'HTTP ${response.statusCode}';
      try {
        detail = (jsonDecode(response.body) as Map<String, dynamic>)['detail']?.toString() ?? detail;
      } catch (_) {}
      return (null, 'Could not get the download link: $detail');
    } on TimeoutException {
      return (null, 'The server took too long to prepare the .docx. Please try again.');
    } catch (_) {
      return (null, 'Backend server offline or unreachable. Check the server URL and Wi-Fi.');
    }
  }
}
