import 'constants.dart';

const kComplaintDescriptionMinLength = 20;

String? validateComplaintDescription(String? value) {
  final text = (value ?? '').trim();
  if (text.isEmpty) {
    return 'Describe what happened and who or what was affected.';
  }
  if (text.length < kComplaintDescriptionMinLength) {
    return 'Add more detail about what happened. Use at least 20 characters.';
  }
  return validateComplaintDescriptionContent(text);
}

String? validateComplaintDescriptionContent(String text) {
  if (RegExp(r'(.)\1{4,}', caseSensitive: false).hasMatch(text)) {
    return 'Remove the repeated characters and explain what happened in words.';
  }
  final tokens = RegExp(r"[a-z0-9']+")
      .allMatches(text.toLowerCase())
      .map((match) => match.group(0)!)
      .toList();
  final word = RegExp(r'^[a-z]{2,}$');
  final meaningful = tokens.where((token) =>
      word.hasMatch(token) && !_complaintFillerWords.contains(token)).length;
  if (meaningful < 4) {
    return 'Use at least four meaningful words. Describe what happened and who or what was affected.';
  }
  final counts = <String, int>{};
  for (final token in tokens) {
    final count = counts.update(token, (value) => value + 1, ifAbsent: () => 1);
    if (count >= 3 && count / tokens.length > 0.6) {
      return 'The word "$token" is repeated too often. Explain what happened in your own words.';
    }
  }
  return null;
}

// Common filler words excluded by the server's description check.
const _complaintFillerWords = {
  'the', 'and', 'or', 'but', 'in', 'on', 'at', 'to', 'for', 'of', 'is', 'it',
  'we', 'you', 'my', 'our', 'this', 'that', 'with', 'from', 'by', 'please', 'po',
  'sa', 'ang', 'mga', 'ug', 'og', 'kay', 'nga', 'diri', 'ako', 'kami', 'nako',
  'mi', 'ko', 'ka', 'na', 'pa', 'yung', 'ng', 'dito', 'doon', 'ay', 'para',
  'naman', 'si',
};

const kPurokMaxLength = 100;
const kLandmarkMaxLength = 250;

String? validateLocationPart(String? value, String label, int maxLength) {
  final text = (value ?? '').trim();
  if (text.isEmpty) return '$label is required.';
  if (text.runes.length > maxLength) {
    return '$label must be $maxLength characters or fewer.';
  }
  return null;
}

/// Used on the LOGIN screen: shows a hint for known role domains.
/// Does NOT block non-domain emails — citizens may use any valid address.
String? validateEmail(String? v) {
  final e = (v ?? '').trim();
  if (e.isEmpty) return 'Enter your email address.';
  if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(e)) {
    return 'Enter a valid email address.';
  }
  return null;
}

/// Used on the REGISTER screen: any real-looking email is accepted.
/// The server will send a verification OTP, so legitimacy is confirmed there.
String? validateRegisterEmail(String? v) {
  final e = (v ?? '').trim();
  if (e.isEmpty) return 'Enter your email address.';
  if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(e)) {
    return 'Enter a valid email address.';
  }
  return null;
}

const String kPasswordRuleHint =
    'Min 8 chars: capital & small letter, number, and special character.';

String? validatePassword(String? v, {bool strict = false}) {
  final p = v ?? '';
  if (p.isEmpty) return 'Enter your password.';
  if (strict) {
    if (p.length < 8) return 'Password must be at least 8 characters long.';
    if (!RegExp(r'[A-Z]').hasMatch(p)) {
      return 'Password must contain at least one capital letter (A-Z).';
    }
    if (!RegExp(r'[a-z]').hasMatch(p)) {
      return 'Password must contain at least one small letter (a-z).';
    }
    if (!RegExp(r'[0-9]').hasMatch(p)) {
      return 'Password must contain at least one number (0-9).';
    }
    if (!RegExp(r'[^a-zA-Z0-9\s]').hasMatch(p)) {
      return 'Password must contain at least one special character (e.g. !@#\$%^&*).';
    }
  }
  return null;
}

String? validateUsername(String? v) {
  final u = (v ?? '').trim();
  if (u.isEmpty) return 'Choose a username.';
  if (u.length < 3) return 'Username must be at least 3 characters.';
  if (u.length > 30) return 'Username must be under 30 characters.';
  if (!RegExp(r'^[a-zA-Z0-9_]+$').hasMatch(u)) {
    return 'Use only letters, numbers, and underscores.';
  }
  return null;
}

String? validateLoginAccount(String? v) {
  final a = (v ?? '').trim();
  if (a.isEmpty) return 'Enter your username or email address.';
  return null;
}

/// Returns the role hint text for a given email, if the domain is a known one.
/// Returns null for ordinary citizen emails (no hint needed).
String? roleHintText(String email) {
  final role = roleFromEmail(email.trim().toLowerCase());
  return switch (role) {
    UserRole.staff => 'Staff account',
    UserRole.admin => 'Administrator account',
    _ => null,
  };
}
