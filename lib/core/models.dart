// Fixed lists used across the app.

class Role {
  static const pending = 'pending';
  static const student = 'student';
  static const mentor = 'mentor';
  static const supervisor = 'supervisor';
  static const it = 'it';

  /// "Not from the lab": signed in, but turned away by IT Support.
  static const declined = 'declined';

  /// Roles IT Support can give. IT Support itself is never listed.
  static const assignable = [student, mentor, supervisor];

  static String label(String r) => switch (r) {
    student => 'Student / Scholar',
    mentor => 'Mentor',
    supervisor => 'Admin / Supervisor',
    it => 'IT Support',
    pending => 'Waiting for a role',
    declined => 'Not from the lab',
    _ => r,
  };
}

const kDegrees = ['PhD', 'MS', 'BS', 'Staff', 'Other'];

/// Each test on a sample moves through these stages on its own.
const kStages = ['With mentor', 'At laboratory', 'Results ready'];

const kDefaultTests = [
  'XRD',
  'FTIR',
  'Raman',
  'UV-Vis',
  'PL',
  'SEM / EDS',
  'TEM',
  'XPS',
  'BET',
  'EPR',
  'Photocatalysis',
  'CV / EIS / GCD',
  'Mott-Schottky',
  'Water splitting',
  'DLS / Zeta potential',
];

const kDefaultLabs = [('GSCWU (in-house)', 'GSCWU, Bahawalpur', 'Lab mentor')];

const kDocKinds = ['Research article', 'Thesis', 'Review article', 'Conference paper'];

const kDocStatuses = [
  'Planning',
  'Waiting for results',
  'Analysing results',
  'Writing',
  'With supervisor',
  'Revising',
  'Submitted',
  'Rejected',
  'Accepted / Published',
];

/// Supervisor review of a thesis or article.
const kReview = ['Not requested', 'Requested', 'In review', 'Done'];

/// Plagiarism report.
const kPlag = ['Not requested', 'Requested', 'Report ready'];
