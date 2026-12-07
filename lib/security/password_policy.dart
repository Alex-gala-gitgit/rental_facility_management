const int passwordMinimumLength = 12;
const int passwordMaximumLength = 72;

const String passwordPolicySummary =
    'Use 12–72 characters with uppercase, lowercase, a number, and a symbol. Do not use spaces, common passwords, or your name/email.';

const Set<String> _commonPasswords = {
  '123456789012',
  'admin123456',
  'homeops360',
  'letmein123',
  'password',
  'password1',
  'password12',
  'password123',
  'qwerty123',
  'welcome123',
};

String? passwordPolicyError(
  String password, {
  String? email,
  String? fullName,
}) {
  if (password.length < passwordMinimumLength ||
      password.length > passwordMaximumLength) {
    return 'Password must be 12–72 characters.';
  }
  if (RegExp(r'\s').hasMatch(password)) {
    return 'Password must not contain spaces.';
  }
  if (!RegExp(r'[A-Z]').hasMatch(password) ||
      !RegExp(r'[a-z]').hasMatch(password) ||
      !RegExp(r'[0-9]').hasMatch(password) ||
      !RegExp(r'[^A-Za-z0-9\s]').hasMatch(password)) {
    return 'Password must include uppercase, lowercase, a number, and a symbol.';
  }

  final normalized =
      password.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  if (_commonPasswords.contains(normalized)) {
    return 'Choose a less common password.';
  }

  final emailName = (email ?? '').trim().toLowerCase().split('@').first;
  if (emailName.length >= 4 && normalized.contains(_normalize(emailName))) {
    return 'Password must not contain your email name.';
  }

  final nameParts = (fullName ?? '')
      .toLowerCase()
      .split(RegExp(r'[^a-z0-9]+'))
      .where((part) => part.length >= 4);
  if (nameParts.any((part) => normalized.contains(part))) {
    return 'Password must not contain your name.';
  }
  return null;
}

String _normalize(String value) =>
    value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
