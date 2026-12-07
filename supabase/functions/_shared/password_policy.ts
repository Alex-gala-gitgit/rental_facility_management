export const passwordPolicySummary =
  'Use 12–72 characters with uppercase, lowercase, a number, and a symbol. Do not use spaces, common passwords, or your name/email.'

const commonPasswords = new Set([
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
])

const normalize = (value: string) => value.toLowerCase().replace(/[^a-z0-9]/g, '')

export const passwordPolicyError = (
  password: string,
  context: { email?: string; fullName?: string } = {},
) => {
  if (password.length < 12 || password.length > 72) {
    return 'Password must be 12–72 characters.'
  }
  if (/\s/.test(password)) return 'Password must not contain spaces.'
  if (
    !/[A-Z]/.test(password) ||
    !/[a-z]/.test(password) ||
    !/[0-9]/.test(password) ||
    !/[^A-Za-z0-9\s]/.test(password)
  ) {
    return 'Password must include uppercase, lowercase, a number, and a symbol.'
  }

  const normalized = normalize(password)
  if (commonPasswords.has(normalized)) return 'Choose a less common password.'

  const emailName = (context.email ?? '').trim().toLowerCase().split('@')[0]
  if (emailName.length >= 4 && normalized.includes(normalize(emailName))) {
    return 'Password must not contain your email name.'
  }

  const nameParts = (context.fullName ?? '')
    .toLowerCase()
    .split(/[^a-z0-9]+/)
    .filter((part) => part.length >= 4)
  if (nameParts.some((part) => normalized.includes(part))) {
    return 'Password must not contain your name.'
  }
  return null
}
