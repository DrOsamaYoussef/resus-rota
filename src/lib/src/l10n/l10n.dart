import 'package:flutter/material.dart';

/// Every string in the app goes through here. Adding a language is adding a
/// map; no screen changes.
class L10n {
  final Locale locale;
  final Map<String, String> _m;

  const L10n(this.locale, this._m);

  static L10n of(BuildContext context) =>
      Localizations.of<L10n>(context, L10n) ?? const L10n(Locale('en'), _en);

  /// Whether the reader is reading Arabic. One question, asked once, so that no
  /// screen writes its own `languageCode == 'ar'` and drifts from the rule.
  bool get isArabic => locale.languageCode == 'ar';

  /// The written rule for digits and dates, and the only door a number or a
  /// date is shown through.
  ///
  /// Item 50 of the build order ("Arabic and English, with one written rule for
  /// digits and dates"); in the product specification R-10, and enforced there
  /// by G-20 - forbidden: a sentence, a label or a date that exists in one
  /// language only, or a date whose digits reverse. The rules document itself
  /// (v1.20) states no language rule: rule 50 there is print, export and share.
  ///
  /// The rule, in one sentence: in Arabic every run of digits is laid out as a
  /// left-to-right run of its own, so a date can never render with its digits
  /// reversed; in English the text is left exactly as it was.
  ///
  /// It is applied in two places and nowhere else:
  ///  * [t] isolates the digit runs of every translated sentence, so a number a
  ///    template carries cannot come out reversed and no screen has to
  ///    remember to wrap it;
  ///  * [digits] isolates a number or a date a screen composes itself, and
  ///    [number], [count], [dayDate], [dateKeyLabel], [monthYear] and [stamp]
  ///    all go through it.
  /// A screen that writes a number or a date straight into a `Text` is the
  /// defect the rule exists to prevent, and test/item50_language_rule_test.dart
  /// fails on one.
  String t(String key) {
    final sentence = _m[key] ?? _en[key] ?? key;
    return isolateDigits(sentence);
  }

  /// The count under a rule's list. A number on its own says nothing about
  /// what it counts, so the number carries its word: "5 breaches", "1 breach",
  /// "5 mokhalafat", "one breach" (his rule, 27 December 2026).
  String breachCount(int count) {
    if (isArabic) {
      return count == 1
          ? 'مخالفة واحدة'
          : '${isolateDigits('$count')} مخالفات';
    }
    return isolateDigits(count == 1 ? '1 breach' : '$count breaches');
  }

  /// Every run of digits in [text], each run isolated on its own.
  ///
  /// A whole sentence is never wrapped: isolating an Arabic sentence would make
  /// it a left-to-right paragraph and turn the sentence around. Only the runs
  /// that carry digits are wrapped, which is why this is not [digits].
  String isolateDigits(String text) {
    if (!isArabic) return text;
    if (!_digitRun.hasMatch(text)) return text;
    return text.replaceAllMapped(_digitRun, (m) => '\u2066${m[0]}\u2069');
  }

  /// A run of digits, with the separators a number, a clock, a date or a ratio
  /// is written with. Two runs side by side stay two runs: "5 12" is not one
  /// number and is not isolated as one.
  static final RegExp _digitRun = RegExp(r'[0-9]+(?:[:.,/-][0-9]+)*');

  /// Rule 51: why a post is open, in the reader's language. The engine hands
  /// over the reason's code, never the sentence.
  String openReason(String code) => t('openReason_$code');

  /// Rule 58: why a doctor could not be brought onto his number.
  String repairReason(String code) => t('repairReason_$code');

  String month(int m) => t('month_$m');

  /// A day as a person reads it: "9 December" / "9 ديسمبر". The ISO form is a
  /// record, not something a doctor is shown.
  /// One conversion for numbers and dates, in both languages.
  ///
  /// A number written inside an Arabic sentence can come out with its digits
  /// reversed: the bidi algorithm treats a run of digits as one more
  /// right-to-left token and lays it out from the wrong end. Wrapping the run in
  /// an isolate (U+2066 ... U+2069) makes it a left-to-right run of its own, so
  /// "21" stays 21 and a date keeps its day on the correct side of its month.
  /// English is returned exactly as it was.
  ///
  /// Every screen formats its numbers and dates through here, so there is one
  /// answer to "how is a number shown" rather than one per widget.
  String digits(String run) {
    if (!isArabic) return run;
    if (!RegExp(r'[0-9]').hasMatch(run)) return run;
    return '\u2066$run\u2069';
  }

  /// The characters bidi isolation adds, taken back off before a stored value is
  /// read. A value that has been through a sentence can come back here - a date
  /// key that was shown and then typed or passed on - and `2026-12-05` must
  /// still parse.
  static String stripBidi(String value) =>
      value.replaceAll(RegExp('[\u2066-\u2069\u200e\u200f\u202a-\u202e]'), '');

  /// A count, isolated the same way. A negative number keeps its sign inside the
  /// run, so the minus is not pushed to the far end of the sentence.
  String number(num n) => digits('$n');

  /// A day as a person reads it: "9 December" / "9 ديسمبر". The ISO form is a
  /// record, not something a doctor is shown.
  String dayDate(DateTime d) => '${digits('${d.day}')} ${month(d.month)}';

  /// A stored yyyy-MM-dd as a person reads it. The ISO form is a record.
  String dateKeyLabel(String key) {
    final parts = stripBidi(key).split('-');
    if (parts.length != 3) return key;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null) return key;
    return dayDate(DateTime(y, m, d));
  }

  /// Weekday names, DateTime.weekday order (1 = Monday).
  String weekday(int w) => t('weekday_$w');

  String weekdayShort(int w) => t('weekday_short_$w');

  /// One letter, as the design draws the seven-day strip: M T W T F S S. The
  /// three-letter form is still used where there is room for it.
  String weekdayLetter(int w) => t('weekday_letter_$w');

  /// A count with its noun. Arabic counts a noun four ways (one, two, three to
  /// ten, eleven and more) and a bare noun beside a number reads as a mistake,
  /// so the noun changes with the count. English needs only the number.
  String count(String unit, int n, {String? englishPlural}) {
    if (!isArabic) {
      // English counts too: "129 shifts", "5 breaches", never "5 breach".
      const plurals = {
        'shift': 'shifts',
        'day': 'days',
        'doctor': 'doctors',
        'breach': 'breaches',
        'post': 'posts',
        'night': 'nights',
        'month': 'months',
        'department': 'departments',
        'request': 'requests',
        'approved': 'approved',
        'block': 'blocks',
        'switch': 'switches',
        'override': 'overrides',
      };
      final plural = englishPlural ?? plurals[unit] ?? '${unit}s';
      return n == 1 ? '$n $unit' : '$n $plural';
    }
    const forms = <String, List<String>>{
      'shift': ['شيفت', 'شيفتان', 'شيفتات', 'شيفتًا'],
      'day': ['يوم', 'يومان', 'أيام', 'يومًا'],
      'doctor': ['طبيب', 'طبيبان', 'أطباء', 'طبيبًا'],
      'breach': ['مخالفة', 'مخالفتان', 'مخالفات', 'مخالفة'],
      'post': ['شيفت', 'شيفتتان', 'شيفتات', 'شيفتًا'],
      'month': ['شهر', 'شهران', 'أشهر', 'شهرًا'],
      'department': ['قسم', 'قسمان', 'أقسام', 'قسمًا'],
      'request': ['طلب', 'طلبان', 'طلبات', 'طلبًا'],
      'approved': ['شهر معتمد', 'شهران معتمدان', 'معتمدة', 'معتمدًا'],
      'night': ['ليلة', 'ليلتان', 'ليالٍ', 'ليلة'],
      'block': ['كتلة', 'كتلتان', 'كتل', 'كتلة'],
      'switch': ['تبديل', 'تبديلان', 'تبديلات', 'تبديلًا'],
    };
    final f = forms[unit];
    if (f == null) return '${digits('$n')} $unit';
    if (n == 0) return 'لا ${f[0]}';
    if (n == 1) return '${f[0]} واحد';
    if (n == 2) return f[1];
    if (n <= 10) return '${digits('$n')} ${f[2]}';
    return '${digits('$n')} ${f[3]}';
  }

  /// The rule label and the breach sentence in the reader's language. The
  /// validator writes its detail in English for the record; a card in Arabic
  /// composes the same sentence again from the breach's key and values, so a
  /// head never reads English in the middle of an Arabic card.
  /// The app's own default shift names, said in the reader's language. A label
  /// the department typed is shown exactly as typed.
  String shiftLabel(String label) {
    if (!isArabic) return label;
    const names = {
      'Morning': 'صباحي',
      'Evening': 'مسائي',
      'Night': 'ليلي',
      'Late': 'متأخر',
      'Night late': 'ليلي متأخر',
    };
    return names[label] ?? label;
  }

  /// The grades the app offers, in the reader's language. Free text is shown as
  /// typed.
  String roleLabel(String role) {
    if (!isArabic) return role;
    const names = {
      'Consultant': 'استشاري',
      'Specialist': 'أخصائي',
      'Registrar': 'نائب أول',
      'Resident': 'مقيم',
      'Intern': 'متدرب',
    };
    return names[role] ?? role;
  }

  /// A measured ceiling with its value, counted: "18 يومًا راحة متتالية".
  String measurePhrase(String measure, int value) {
    if (!isArabic) return '$value ${t('measure_$measure')}';
    switch (measure) {
      case 'daysOffInRow':
        return '${count('day', value)} راحة متتالية';
      case 'blocks':
        return count('block', value);
      case 'singleDayBlocks':
        return '${count('block', value)} من يوم واحد';
      case 'familySwitches':
        return '${count('switch', value)} بين العائلات';
      case 'blockLength':
        return 'أطول كتلة ${count('day', value)}';
    }
    return '$value ${t('measure_$measure')}';
  }

  /// A stored timestamp as a person reads it: "21 December 2026, 04:35". The
  /// ISO form is a record, not something a head is shown, and the milliseconds
  /// in it mean nothing to him.
  String stamp(String iso) {
    final parsed = DateTime.tryParse(stripBidi(iso));
    if (parsed == null) return iso;
    final local = parsed.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '${dayDate(local)} ${digits('${local.year}')}, ${digits('$hh:$mm')}';
  }

  /// A month and a year as a person reads it: "December 2026" / "ديسمبر 2026".
  /// The one way the app names a month outside a single day, so a period is
  /// never written with the framework's own date formatter, which counts in
  /// Arabic-Indic digits in Arabic and so reads in a second digit set.
  String monthYear(int year, int m) => '${month(m)} ${digits('$year')}';

  String ruleLabel(int rule) =>
      isArabic ? 'القاعدة ${digits('$rule')}' : 'Rule $rule';

  String measureName(String m) {
    if (!isArabic) return m;
    const names = {
      'blocks': 'عدد الكتل',
      'singleDayBlocks': 'الكتل ليوم واحد',
      'familySwitches': 'تبديل العائلات',
      'blockLength': 'طول الكتلة',
      'daysOffInRow': 'أيام الراحة المتتالية',
    };
    return names[m] ?? m;
  }

  String breachText(String? key, Map<String, String> args, String fallback) {
    // The reported ceilings read as a phrase in both languages; in English the
    // engine's own identifier ("daysOffInRow") is not a sentence a head reads.
    if (key == 'ceiling') {
      final value = int.tryParse(stripBidi(args['value'] ?? '')) ?? 0;
      final measure = measurePhrase(args['measure'] ?? '', value);
      return isArabic
          ? '$measure فوق سقف ${isolateDigits(args['cap'] ?? '')}'
          : '$measure over a ceiling of ${args['cap'] ?? ''}';
    }
    if (key == 'coverShort') {
      final when = dateKeyLabel(args['date'] ?? '');
      final where = when.isEmpty ? '' : '$when, ';
      return isArabic
          ? '$whereالمنصب ${args['code'] ?? ''} بلا طبيب'
          : '$where${t('postWord')} ${args['code'] ?? ''} has no doctor';
    }
    if (key == 'numberOff' && !isArabic) {
      final clause = shortWhyEn(args);
      return clause.isEmpty ? fallback : '$fallback - $clause';
    }
    // The day a breach falls on is carried by the line that shows it, not by
    // the sentence: a sentence with the day inside it cannot be gathered with
    // the other days of the same breach, which is how one fact became thirty-one
    // rows (his rule, 27 December 2026).
    if (key == 'awayShift' && !isArabic) {
      return 'on the rota on a day of his absence';
    }
    if (key == 'coverNoOneAllowed') {
      return isArabic
          ? '${args['code'] ?? ''} في التغطية ولا يوجد طبيب مسموح له بالعمل عليه، '
              'لذا لا يمكن ملؤها كما هي.'
          : '${args['code'] ?? ''} is on the cover and no doctor is allowed to '
              'work it, so the cover cannot be filled as it stands.';
    }
    if (key == null || !isArabic) return fallback;
    // Every value a sentence carries goes through the same door as the sentence
    // itself: hours, caps, ratios and codes are digit runs too, and an hour
    // written "11.5" inside an Arabic clause reverses like a date does.
    String a(String k) => isolateDigits(args[k] ?? '');
    int n(String k) => int.tryParse(stripBidi(args[k] ?? '')) ?? 0;
    switch (key) {
      case 'coverShort':
        return 'نقص ${count('shift', n('n'))} ${a('code')} '
            '(${a('placed')} من ${a('want')})';
      case 'numberOff':
        final clause = shortWhyAr(args);
        return '${count('shift', n('got'))} مقابل رقم ${a('target')}'
            '${clause.isEmpty ? '' : ' - $clause'}';
      case 'awayShift':
        return 'على الجدول وهو غائب';
      case 'beforeStart':
        return 'على الجدول قبل بداية عقده في ${dateKeyLabel(a('start'))}';
      case 'leaveOnLeave':
        return 'عمل ${a('code')} في إجازة';
      case 'leaveNotAllowed':
        return 'عمل ${a('code')} وهو غير مسموح له';
      case 'weekend':
        return 'عمل في يوم راحة أسبوعية';
      case 'runDays':
        return '${count('day', n('n'))} متتالية';
      case 'blockShape':
        return '${a('shifts')} شيفت في ${a('blocks')} بلوك، متوسط ${a('avg')} مقابل هدف ${a('target')}، ومنها ${a('singles')} بلوك يوم واحد';
      case 'runNights':
        return '${count('night', n('n'))} متتالية';
      case 'restGap':
        return '${a('h')} ساعة راحة بعد ${a('code')}';
      case 'noDayOff':
        return '${a('a')} ثم ${a('b')} بدون يوم راحة';
      case 'hoursDay':
        return '${a('h')} ساعة في يوم واحد مقابل سقف ${a('cap')}';
      case 'hoursWeek':
        return '${a('h')} ساعة في الأسبوع ${a('w')} مقابل سقف ${a('cap')}';
      case 'hoursMonthOver':
        return '${a('h')} ساعة في الشهر مقابل سقف ${a('cap')}';
      case 'hoursMonthUnder':
        return '${a('h')} ساعة في الشهر مقابل حد أدنى ${a('cap')}';
      case 'ceiling':
        // The value is counted with its measure, so it reads as a phrase and
        // not as a name followed by a number.
        return '${measurePhrase(a('measure'), n('value'))} فوق سقف ${a('cap')}';
    }
    return fallback;
  }

  static const List<Locale> supported = [Locale('en'), Locale('ar')];
}

class L10nDelegate extends LocalizationsDelegate<L10n> {
  const L10nDelegate();

  @override
  bool isSupported(Locale locale) =>
      L10n.supported.any((l) => l.languageCode == locale.languageCode);

  @override
  Future<L10n> load(Locale locale) async => L10n(
        locale,
        locale.languageCode == 'ar' ? _ar : _en,
      );

  @override
  bool shouldReload(L10nDelegate old) => false;
}

const Map<String, String> _en = {
  'appTitle': 'Resus-Rota',
  'tagline': 'Shift schedules for hospital departments',
  'home': 'Home',
  'setup': 'Department setup',
  'month': 'Month',
  'openMonth': 'Open the month',
  'settings': 'Settings',
  'appSettings': 'App settings',
  'aboveTheMinimum': 'The month carries {n} shifts above the minimum.',
  'belowTheMinimum': 'The month is {n} shifts below the minimum.',
  'theArithmetic': 'The arithmetic',
  'requestsNeedApproval': '{n} requests need your approval',
  'leftHoursMinutes': '{h}h {m}m left',
  'leftMinutes': '{m}m left',
  'inMinutes': 'in {m} min',
  'workedDaysInRow': '{name} has worked {n} days in a row.',
  'fourthNight': '{name} is on his fourth night.',
  'onLeaveToday': 'On leave today: {names}.',
  'leaveTouchesApproved': 'This leave lands on an approved month: {months}. The month keeps its approval, and it no longer matches what was signed.',
  'backTomorrow': 'Back tomorrow: {names}.',
  'nextSevenDays': 'The next seven days',
  'language': 'Language',
  'theme': 'Theme',
  'cancel': 'Cancel',
  'deleteDoctor': 'Delete this doctor?',
  'deleteShift': 'Delete this shift code?',
  'deleteShiftBody': 'Code {code} will be taken out of the department, and the days that ask for it lose that post.',
  'deleteDoctorBody': '{name} will be taken off the department. His days in months already built are not changed.',
  'thisDoctor': 'this doctor',
  'save': 'Save',
  'add': 'Add',
  'delete': 'Delete',
  'edit': 'Edit',
  'editShiftType': 'Shift type',
  'editEveryCode': 'Every shift type the department has',
  'editDoctor': 'Doctor',
  'editFits': 'Fits his settings',
  'editOpenValue': 'no doctor on it',
  // The approval rule of 29 December 2026: who has the right, and what the
  // sheet says about it before the button.
  'editApprovedHeadsOnly': 'Approved month · heads only',
  'editWillBeMarked': 'This cell will be marked as edited.',
  'editYourShiftHead': 'Your shift · the head approves',
  'editApprovedHeadApproves': 'Approved month · the head approves',
  'editSendOnly': 'You send the change; the head takes it.',
  'editSendToHead': 'Send to the head',
  'editSwapColleague': 'A swap · {name} agrees first',
  'editSwapBody': 'The colleague agrees, then the head.',
  'editAskColleague': 'Ask {name}',
  'editNotYours': 'Only the head changes this cell.',
  'editRequestSent': 'Sent. The head has it.',
  'editSwapSent': 'Sent. {name} answers first, then the head.',
  'editGivesHis': 'his shift',
  'editCodeAndNote': '{code} · {note}',
  'editTakesHis': 'his shift',
  'edited': 'edited',
  'editNotAllowed': 'Not one of his allowed shifts. The check will name it.',
  'editOnLeave': 'He is on leave that day. The check will name it.',
  'editWeekend': 'He does not work weekends. The check will name it.',
  'editWeekday': 'Not one of his weekdays. The check will name it.',
  'allowedWeekdays': 'Allowed weekdays',
  'allowedWeekdaysHint': 'None selected means every day.',
  'done': 'Done',
  'department': 'Department',
  // The tab label, which has to share one bar with five other labels on a
  // 390-wide phone: the full word wraps to two lines there and breaks the bar,
  // so the tab says Dept while the room's own header says Department setup.
  'departmentTab': 'Dept',
  'unnamedDepartment': 'Unnamed department',
  'newDepartment': 'New department',
  'newDepartmentHint': 'Set up a second department from the beginning',
  'hospital': 'Hospital',
  'shifts': 'Shift codes',
  'coverage': 'Daily coverage',
  'dayCover': 'A day with its own cover',
  'dayCoverNote': 'The weekday cover is the default. A day you set here uses its own cover, and the other days of that weekday stay as they are.',
  'dayCoverNone': 'No day has its own cover this month.',
  'dayCoverAdd': 'Set a day',
  'rules': 'Rules',
  'doctors': 'Doctors',
  'total': 'Total',
  'analysisTable': 'Analysis table',
  'generate': 'Generate month',
  'generating': 'Building the month',
  'generateFailed': 'The month could not be built',
  'generatingBody': 'The table is built on this device, offline. A large department takes longer.',
  'generateProgressOf': '{done} of {total}',
  'generateOfCeiling': 'of',
  'generateStage': 'Stage',
  'generateCoverage': 'Cover {done} of {total}',
  'stage_hardSet': 'the cover',
  'stage_numbers': 'the numbers',
  'stage_otherHardRules': 'the other hard rules',
  'stage_largestDeviation': 'the widest gap',
  'stage_totalDeviation': 'the sum of the gaps',
  'stage_gathering': 'gathering',
  'stage_preferences': 'preferences',
  'generateProgressLabel': 'Attempts run',
  'generateCancelled': 'Stopped. No month was saved.',
  'numberBeyondTitle': 'Numbers the calendar cannot hold',
  'numberBeyondLine': '{name}: number {number}, available days {days}, most possible {max}',
  'numbersBeyondTotal': 'The numbers add up to {numbers}, and the days can hold {days}',
  'numberBeyondBody': 'The month will be built with these numbers as they are, and it will end short by what the calendar cannot hold.',
  'continueAnyway': 'Build anyway',
  'generatingBodyServer': 'The month is built on the server. A large department takes longer.',
  'solvedOnDevice': 'Solved on this phone, with no server involved.',
  'stop': 'Stop',
  'generateTooLong': 'Building the month took too long and was stopped. Nothing was saved.',
  'generateBackgrounded': 'The solve stopped when the phone went to the background. Nothing was saved.',
  'generateUnproven': 'The month came back unproven, so it was not saved. Build it again.',
  'regenerate': 'Generate again',
  'monthLockedTitle': 'This month is approved',
  'notInThisMonth': 'joined after this month was built and hold nothing in it. Generate the month again to include them.',
  'rule44Line': '{doctor}: more than one stretch of the same shift family this month ({count} switches). Rule 44 is reported, not enforced: the month can still be built and approved.',
  'monthNotBuilt': 'This month has not been built yet, so there are no build numbers to report.',
  'monthNumbers': 'Numbers for this month',
  'surplusLine': '{posts} posts the department needs \u00b7 {surplus} surplus distributed',
  'importedMonth': 'Imported from a sheet',
  'monthLockedBody': 'An approved month is locked and is not built again. Take it back to draft on the month screen if it has to change, or build a different month.',
  'export': 'Export',
  'exportCsv': 'Spreadsheet (CSV)',
  'totalsCsv': 'Totals (CSV)',
  'exportHtml': 'Printable page',
  'emptyTitle': 'Set up your department',
  'emptyBody':
      'Add your shift codes, what each day asks for, your rules and your doctors. The month is built from that.',
  'startSetup': 'Start setup',
  'noConfig': 'No department yet',
  'name': 'Name',
  'code': 'Code',
  'start': 'Start',
  'end': 'End',
  'targetShifts': 'Shifts a month',
  'allowedShifts': 'Allowed shifts',
  'preferredShifts': 'Preferred shifts',
  'unavailable': 'Leave and days off',
  'worksWeekends': 'Works weekends',
  // Where a month that exists came from. Two keys, because a month built on the
  // server and a month built on the device are not the same fact, and the record
  // already distinguishes them by its solver version.
  'builtOffline':
      'Built offline on this device by the fallback engine. Provisional.',
  'builtOnServer': 'Built on the server engine ({engine}).',
  // Rule 68: the day a contract starts, on the doctor's own row.
  'startDate': 'Start date',
  'startDateHint': 'yyyy-mm-dd, empty if he was there from the first day',
  'leftDate': 'Contract ends',
  'leftDateHint': 'yyyy-mm-dd, empty if he is staying on',
  'leftDateBad': 'That end date cannot be read. Write it as yyyy-mm-dd.',
  'targetProratedNote':
      'His month target is pro-rated over the days his contract covers.',
  'startDateBad': 'Use a date like 2027-02-15',
  // Rule 67: an absence belongs to the month, not to the doctor.
  'recordAbsence': 'Record an absence',
  'absence': 'Absence',
  'absenceFrom': 'Away from',
  'absenceTo': 'Until, empty for the end of the month',
  'absenceReason': 'Reason',
  'absenceBad': 'Use a date like 2027-02-10',
  'absenceSaved': 'The absence is recorded. Build the month again to apply it.',
  'absenceLine': 'away',
  'toEndOfMonth': 'to the end of the month',
  // Item 7: the smallest change that would fill a post nobody holds.
  'changeAddShift': 'One more shift for {doctor} would fill {date} · {code}',
  'changeAllowCode': 'Allowing {doctor} the {code} shift would fill {date}',
  'changeLowerCover': '{date} · {code} has nobody to take it: one post fewer that day',
  'pins': 'Fixed shifts',
  'addShift': 'Add shift',
  'addDoctor': 'Add doctor',
  'doctorNeedsName': 'Write the doctor\'s name.',
  'doctorNeedsShift': 'Tick at least one shift he can work.',
  'shiftCode': 'Shift code',
  'role': 'Role',
  'maxConsecutiveShifts': 'Most days in a row',
  'searchBudgetMinutes': 'Search limit (minutes)',
  'searchBudgetAttempts': 'Search attempts allowed',
  'emptyPostPriority': 'Posts left empty first',
  'emptyPostPriorityHint':
      'When a month cannot fill every post, the one at the top is left empty first. A code not named here ranks after every code that is.',
  'emptyPostPriorityNone': 'No order yet: nights are the last thing left empty.',
  'maxConsecutiveNights': 'Most nights in a row',
  'minRestHours': 'Rest between shifts (hours)',
  'noBackward': 'No earlier start the next day without a day off',
  'targetTolerance': 'Allowed gap from the number',
  'blockTarget': 'Preferred run of the same shift',
  'weekendDays': 'Weekend days',
  'coverArithmetic': 'This cover asks for {posts} posts in {month}; your doctors are owed {owed} shifts.',
  'coverSurplusGap': 'So {extra} extra shifts will go to the thinnest days unless a code below takes a surplus first.',
  'coverSurplusGapOne': 'So the one extra shift will go to the thinnest days unless a code below takes a surplus first.',
  'postsPerWeek': 'posts a week',
  'doctorsCount': 'doctors',
  'filled': 'filled',
  'unfilled': 'unfilled',
  'number': 'number',
  'breaches': 'Rule breaches',
  'noBreaches': 'No rule breaches',
  'notGenerated': 'Not generated yet',
  'allShifts': 'All shifts',
  'capacityWarning': 'The doctors are owed {owed} shifts against a cover of {cover}. The extra {extra} will go to the thinnest days unless a code takes a surplus first.',
  'generateHint': 'The month is built from the department setup, offline.',
  'monthNotGenerated': '{month} has not been generated yet.',
  'generateAction': 'Generate',
  'generateBlockedNoDepartment': '{month} cannot be generated yet: no department is set up.',
  'generateBlockedNoDoctors': '{month} cannot be generated yet: the department has no doctors.',
  'generateBlockedNoCover': '{month} cannot be generated yet: no cover is set.',
  'generateDone': 'The month is built.',
  'openSettings': 'Open settings',
  'coveredNeeded': 'covered / needed',
  'guidedMode': 'Guided path',
  'advancedMode': 'Full settings',
  'nightWindow': 'Night window',
  'nightWindowHint': 'Night is any shift starting at or after this time.',
  'nightWindowUnset':
      'Not set yet: the default 18:00 night start is being used. Confirm it so '
          'the night count is the department\'s own.',
  'nightStartsAt': 'Night starts at',
  'nightWindowAsk':
      'Night starts at 18:00, the default. Confirm or change it, and the month '
          'is built with it.',
  'confirmNightWindow': 'Build with this window',
  'overtimeAcceptPercent': 'Overtime: share of accepters used',
  'overtimeDays': 'Overtime days',
  'overtimeDaysHint':
      'The days an overtime shift may go to. Leave empty and each doctor\'s '
          'own allowance applies.',
  'noOvertimeDays': 'No days set: the per-doctor allowance applies.',
  'addOvertimeDay': 'Add a day',
  'leaveHint': 'Tap a day to mark leave',
  'warning': 'Check',
  'emptyCell': 'open',
  'exported': 'File written',
  'downloaded': 'Downloaded',
  'exportFailed': 'The export failed',
  'sentToPrinter': 'Sent to the printer',
  'settingsHint': 'Themes and language apply everywhere.',
  'pickTheme': 'Pick a theme',
  'paletteRoles': 'Background, surface, primary, accent, warning',
  'sampleGrid': 'Schedule preview',
  'saved': 'Saved',
  'today': 'Today',
  'todayNoMonth': 'This month has not been built yet.',
  // The month is named: the bar above this card shows the month in hand,
  // which is not always the month today falls in, and "this month" read as
  // the one in the bar. The sentence is about the month that holds today.
  'todayDraftMonth': '{month} is a draft.',
  'todayNoPosts': 'No shift is set for today.',
  'editSavedRecorded': 'Saved. Approval will record this: ',
  // The state of a shift that has finished, spoken and not printed: the
  // approved design fades the row and writes no word on it.
  'ended': 'ended',
  'ruleWarning': 'rule {n} — {name}: {detail}',
  'editNoOwner': 'This month is approved and no account owns the department, so anyone holding this app can edit it. Claim the department with an account to close that.',
  'draft': 'Draft',
  'savedDraft': 'Saved, still editable',
  'inReview': 'Sent to the doctors, waiting for their answers',
  'reviewSentOn': 'Sent on',
  'reviewDueBy': 'Answers due by',
  'reviewOf': 'of',
  'reviewAnswered': 'answered',
  'reviewNotYetAnswered': 'Not yet answered:',
  'reviewEveryoneAnswered': 'Everyone has answered.',
  'forceTitle': 'Approve over an objection',
  'forceBody': 'A doctor objected, so this month cannot close by itself. '
      'Approving now records that you decided over the objection.',
  'forceReason': 'Why you are approving anyway',
  'forceConfirm': 'Approve and record',
  'forceAction': 'Approve over the objection',
  'deemedApproved': 'Approved by silence - nobody objected before the window closed',
  'allAnsweredApproved': 'Approved - everyone answered',
  'forcedApproved': 'Approved over an objection',
  'reviewClosedOn': 'Closed on',
  'neverAnswered': 'Never answered:',
  'forcedByLabel': 'Approved over the objection by',
  'forceReasonLabel': 'Reason:',
  'approved': 'Approved',
  'approve': 'Approve',
  'savedStillEditable': 'Saved, still editable',
  'deleteMonth': 'Delete this month',
  'deleteMonthDone': '{month} deleted.',
  'deleteMonthBody': 'Delete {month}? Its days go with it. The department, the '
      'doctors and every other month stay as they are.',
  'deleteMonthApprovedBody': 'Delete {month}? It is APPROVED, and deleting it '
      'removes the approved sheet this department signed. The department, the '
      'doctors and every other month stay as they are.',
  'revertToDraft': 'Back to draft',
  'saveMonth': 'Save',
  'approvedBy': 'Approved by',
  'lockedHint': 'Approved months are locked. They print, export and carry to the next month.',
  'exportNeedsApproval': 'Approve the month before it can print or export',
  'previousVersion': 'A file was exported from an earlier version of this month.',
  'shiftsFilled': 'shifts filled',
  'of': 'of',
  'everyoneOnNumber': 'every doctor on their number',
  'coverStillOpen': 'of cover still open',
  'offNumber': 'off number',
  'breachCount': 'rule breaches',
  'week': 'Week',
  'gridHint': 'Tap a shift to see the full names.',
  'onDuty': 'On duty',
  'builtWithSettings': 'Built with settings',
  'builtWithSettingsUnknown':
      'Built before the month kept its settings: judged against the current ones',
  'grid': 'Grid',
  'list': 'List',
  'weekday_short_1': 'Mon',
  'weekday_short_2': 'Tue',
  'weekday_short_3': 'Wed',
  'weekday_short_4': 'Thu',
  'weekday_short_5': 'Fri',
  'weekday_short_6': 'Sat',
  'weekday_short_7': 'Sun',
  'weekday_letter_1': 'M',
  'weekday_letter_2': 'T',
  'weekday_letter_3': 'W',
  'weekday_letter_4': 'T',
  'weekday_letter_5': 'F',
  'weekday_letter_6': 'S',
  'weekday_letter_7': 'S',
  'note_unfilledDay': 'unfilled on day',
  'note_ceiling': 'against a ceiling of',
  // The engine's report, one sentence per code it emits. A code with no line
  // here still renders (its own name and its values), so this map can grow
  // without a screen breaking; the codes below are the ones the generator and
  // the month engine actually emit today.
  'note_shortfall': 'the cover is short',
  'note_surplusPlaced': 'extra shifts placed',
  'note_surplusNoDistributableCode':
      'no shift code is marked distributable in surplus, so the surplus cannot be placed',
  'note_surplusUnplaced':
      'the numbers paid for these posts and no day could take them',
  'note_coverShortBesideSurplus':
      'cover posts are open while the month also carries surplus posts',
  'note_shortOfNumbers': 'shifts the numbers paid for and no day could take',
  'note_surplusFairness': 'extra shifts placed by the fairness order',
  'note_overPosts': 'posts beyond the rule',
  'note_overTarget': 'over his number',
  'note_overtimeGap': 'overtime still missing',
  'note_overtimePlaced': 'overtime placed',
  'note_overtimeUnfilled': 'overtime posts left open',
  'note_overtimeRefused': 'overtime refused',
  'note_overtimeLastResort': 'overtime used to reach the cover',
  'note_overtimeWithoutShortfall': 'over the numbers with no shortfall',
  'note_unfilledPost': 'open post',
  'measure_blocks': 'blocks',
  'measure_singleDayBlocks': 'one-day blocks',
  'measure_familySwitches': 'family switches',
  'measure_blockLength': 'longest block, days',
  'measure_daysOffInRow': 'days off in a row',
  'cap': 'cap',
  'exportDate': 'Date',
  'exportDay': 'Day',
  'exportPost': 'Post',
  'exportDoctor': 'Doctor',
  'exportShifts': 'Shifts',
  'exportNumber': 'Number',
  'exportDifference': 'Difference',
  'exportTotals': 'Totals',
  // The words the printed sheet fixes in place. They were English constants in
  // the exporter until 23 December 2026, so an Arabic department signed an
  // English-headed page; his rule that day: "الطباعه حسب اللغة المختارة من التطبيق".
  'exportNo': 'No.',
  'exportRotaTitle': 'DUTY ROTA FOR',
  'exportLegend': 'LEGEND:',
  'coveredShifts': 'Covered',
  'sendToDoctors': 'Send to the doctors',
  'sendToCount': 'It goes to this many doctors:',
  'sendWindow': 'They have this many hours to answer:',
  'send': 'Send',
  'hours': 'hours',
  'sendNobodyYet': 'No one can answer yet: the doctor side is not in this build, '
      'so the month will wait with nobody able to respond.',
  'sendRefusedApproved': 'An approved month cannot be sent for review.',
  'sendRefusedAlreadySent': 'This month is already with the doctors.',
  'sendRefusedNoDoctors': 'No doctor has a number in this month, so there is no one to ask.',
  'exportContact': 'Contact info',
  'exportOnLeave': 'Doctors on leave',
  'exportFrom': 'From',
  'exportTo': 'To',
  'exportType': 'Type',
  'exportPage': 'page',
  'exportOf': 'of',
  'capacity': 'Capacity',
  'requirement': 'Requirement',
  'surplus': 'surplus',
  'numbersAbovePosts': "the doctors' numbers are this many above the posts:",
  'numbersAbovePostsHead': "the doctors' numbers are",
  'moreThanItCanCarry': "above the rule's cover",
  'surplusNotPlaced': 'surplus posts could not be placed',
  'surplusRanOutAt': 'the surplus ran out at row',
  'numbersUnmetHead': 'the month cannot meet',
  'numbersUnmetTail':
      "of those numbers: a day takes at most the extras the panel allows",
  'numbersTotal': 'numbers total',
  'againstPosts': 'against',
  'cannotReach': 'cannot reach their number',
  'postsAboveNumbers': 'the posts are this many above the numbers:',
  'shortfall': 'shortfall',
  'planBalanced': 'cover and numbers meet',
  'notBalanced': 'the arithmetic meets but the month does not',
  'lookBackDays': 'Days read from the previous month',
  'dataSection': 'Your data',
  'dataSectionHint': 'Two resets. Each writes a backup of what it deletes first.',
  'clearRosters': 'Clear rosters',
  'clearRostersWhat':
      'This deletes every month and every roster, for every department:',
  'clearRostersKeeps':
      'It keeps your doctors, your shift types and your settings.',
  'clearRostersDone': 'Every month and roster is deleted',
  'factoryReset': 'Factory reset',
  'factoryResetWhat':
      'This deletes everything and puts the app back to how it shipped:',
  'settingsToo': 'your settings: the language, the theme, the rules and the codes',
  'noUndo': 'There is no undo. The backup file is the only copy afterwards.',
  'backupFirst':
      'A backup of exactly what is deleted is written first. If it cannot be '
          'written, nothing is deleted.',
  'backupSaved': 'backup saved',
  'backupFailed': 'The backup could not be written, so nothing was deleted.',
  'factoryResetDone': 'The app is back to how it shipped',
  'typeToConfirm': 'Type {word} to confirm',
  'confirmWord': 'RESET',
  'surplusOrder': 'Surplus order',
  'surplusOrderHint':
      'The pairs on this list take the surplus first, in this order. Anything '
          'not on it takes what is left after them. No list means the thinnest '
          'days. There is no exclusion control: a day that should take none '
          'sits at the bottom of the list.',
  'surplusOrderNone': 'No order set: the surplus goes to the days with the thinnest cover.',
  'surplusNoDistributable':
      'No shift is marked as taking a surplus. Mark one in the shift code first.',
  'distributable': 'Takes a surplus',
  'distributableHint': 'On: this shift can carry an extra post when there is one to place.',
  'distributableOffHint':
      'Off: the surplus is not placed and doctors can finish under their number.',
  'addRow': 'Add',
  'weekStart': 'The week starts on',
  'weekStartHint': 'Which day the grid and the week headers begin with.',
  'remove': 'Remove',
  'blockCeilings': 'Block ceilings (reported, never enforced)',
  'maxBlocks': 'Most blocks',
  'maxSingleDayBlocks': 'Most one-day blocks',
  'maxFamilySwitches': 'Most family switches',
  'blockMaxDays': 'Longest block, days',
  'daysOffRules': 'Days off',
  'notSet': 'not set',
  'daysOffPerLongBlock': 'Days off after a long block',
  'daysOffPerShortBlock': 'Days off after a short block',
  'daysOffBlockThreshold': 'A long block is at least, days',
  'maxDaysOffInRow': 'Most days off in a row',
  'hospitalLogo': 'Hospital logo',
  'chooseImage': 'Choose image',
  'removeLogo': 'Remove',
  'logoHint': 'Optional. Shown in the app header and on the printed sheet.',
  'logoPosition': 'Logo position',
  'left': 'Left',
  'center': 'Centre',
  'right': 'Right',
  'seed': 'Seed',
  'approvalRefused': 'Approving records these',
  'lockedMonth': 'Locked - switch the month back to draft to edit',
  // His decision of 28 December 2026: the proration is the default's business.
  // A number written on the month is executed as written, so this switch may
  // never be read as "round my month down".
  'prorateTarget': 'Prorate a doctor\'s number over the days he is here',
  'prorateTargetNote':
      'Affects the default from the settings only. A number written on a month '
          'is used exactly as written, with no proration.',
  'fairnessTolerance':
      'Fairness tolerance (weekend and holiday shifts)',
  'fairnessWindow': 'Fairness window (any one code)',
  'paperSize': 'Paper size',
  'cannotGenerate': 'A month cannot be generated yet',
  // The Month tab's two empty states, his design of 21 December and the build
  // lane's keys: one sentence per reason, so the screen shows a key and never
  // composes a sentence of its own.
  'missingForGeneration': 'The department is missing',
  'notFeasible': 'This month cannot be fully covered',
  'generateAnyway': 'Generate anyway',
  'hoursLimits': 'Hours limits',
  'hoursLimitsHint': 'Numbers your department sets. Left unset, nothing is checked.',
  'maxHoursPerDay': 'Most hours in a day',
  'maxHoursPerWeek': 'Most hours in a week',
  'maxHoursPerMonth': 'Most hours in a month',
  'minHoursPerMonth': 'Fewest hours in a month',
  'holidays': 'Official holidays',
  'holidaysHint': 'Dates your department counts as holidays. Counted in fairness like a weekend day.',
  'noHolidays': 'None set',
  'addHoliday': 'Add a date',
  'whatIsShort': 'What this month will be short of',
  'loadExample': 'Load the example department',
  'loadWard': 'Load the small ward example',
  'phone': 'Phone',
  'phoneHint': 'Printed in the contact block of the sheet',
  'leaveShortfall': 'Short because of leave',
  'reachable': 'reachable',
  'worked': 'worked',
  'leaveDays': 'leave days',
  'leave': 'Leave',
  'from': 'From',
  'to': 'To',
  'type': 'Type',
  'annualLeave': 'Annual leave',
  'leaveTypes': 'Leave types',
  'leaveTypesHint':
      'The leave names your department uses. A leave takes one of them, and the sheet prints it.',
  'noLeaveTypes': 'None named yet',
  'addLeaveType': 'Add a type',
  'leaveTypeNewHint': 'Type a name, or pick one above',
  'repairNumbers': 'Repair the numbers',
  'repairTitle': 'Repair by moving shifts',
  'repairBody':
      'Shifts are moved between doctors. No day is rebuilt, and no post is added or dropped.',
  'repairNone': 'Nothing can be moved: the reasons are below.',
  'repairApply': 'Apply the moves',
  'repairDone': 'The month was repaired.',
  'repairLocked': 'An approved month is locked. Take it back to a draft first.',
  'repairReason_rest': 'the rest he would lose',
  'repairReason_blocks': 'the block limits',
  'repairReason_noFreeDay': 'every day he could take is already his',
  'repairReason_numberHeld':
      'every post that could move is held by a doctor who needs it',
  'repairReason_surplus':
      'the month holds more posts than the numbers pay for',
  'openReason_rest': 'the rest it would break',
  'openReason_blocks': 'the block limits',
  'openReason_noEligibleDay': 'no doctor free that day',
  'openReason_free': 'a doctor was free to take it',
  'arrangementsTried': 'arrangements tried',
  'overtimeLastResort': 'overtime, the month was short',
  'absencePaidFromSurplus': 'paid for out of the surplus',
  'overtimeWithoutShortfall': 'above his number with no shortfall',
  'why': 'why',
  'noHoursCode': 'No hours (supervision): fills a post, counts no hours',
  'noApprover': 'No one signed in',
  'headNameMissing':
      'A name is needed: the approval is recorded under it.',
  'headIdentityNoConfig':
      'There is no department to save this under, so the name cannot be '
          'recorded. Open the department settings first.',
  'approvalRecordedNothing':
      'The month was not approved. Nothing was recorded.',
  'headIdentityTitle': 'Who is approving?',
  'headIdentityBody': 'The approver line on the printed sheet carries your name '
      'and title. It is never taken from a doctor in the list.',
  'headName': 'Head of department',
  'headTitle': 'Title',
  'chiefSignature': 'First signature line',
  'directorSignature': 'Second signature line',
  'directorName': 'Name above the second line',
  'directorNameHint': 'Printed above the second signature, as your sheet prints it',
  'signatureHint': 'Printed under the grid, in your department\'s words',
  'chiefSign': 'Chief, A & E Dept',
  'directorSign': 'Director, Medical Administration',
  'shiftKind': 'What kind of shift',
  'kind_clinical': 'Clinical',
  'kind_supervision': 'Supervision',
  'kind_administrative': 'Administrative',
  'kind_educational': 'Educational',
  'inviteDoctor': 'Send this doctor his month',
  'inviteHint': 'He opens the link and sees his own month only - no account, no sign-up. He can ask for a swap, a leave day, or object to a shift, and sends you back a code to paste in the review.',
  'inviteNeedsMonth': 'Generate this month first, then the link carries it.',
  'copyLink': 'Copy the link',
  'requests': 'Requests',
  'pasteRequestCode': "Paste a doctor's code",
  'pasteCodeHint': 'Paste the code he sent you. Nothing changes until you accept it.',
  'noRequests': 'No requests are waiting.',
  'awaitingYou': 'waiting for you',
  'accepted': 'accepted',
  'decidedAt': 'decided {at}',
  'refused': 'refused',
  'returnForAmendment': 'Send back for amendment',
  'returnHint': 'It stays open and the next move is his. Say what he should change.',
  'colleagueAgreed': 'The colleague agreed',
  'colleagueAgreedAction': 'The colleague agreed',
  'colleagueRefusedAction': 'The colleague refused',
  'colleagueHint': 'Record what the other doctor said. The head decides after it.',
  'stateReturnedForAmendment': 'sent back for amendment',
  'stateAwaitingColleague': 'with the other doctor',
  'stateRefusedByColleague': 'refused by the other doctor',
  'accept': 'Accept',
  'refuse': 'Refuse',
  'yourAnswer': 'Your answer to him',
  'acceptLeaveHint': 'This adds the days to his own record as leave. Generate the month again to apply it to the table.',
  'acceptOtherHint': 'This records your acceptance. The table itself is unchanged: edit the day yourself, through the same checks as any other edit.',
  'refuseHint': 'Nothing changes. Your reason stays with the request.',
  'acceptedLeaveNote': 'Leave added to his record. Generate the month again to apply it.',
  'leavePastStayWorked': 'in this range have already passed and stay as worked',
  'leaveAllPast': 'Every day in this range has already been worked, so no leave was added.',
  'leaveEndBeforeStart': 'The last day cannot be before the first.',
  'leaveStartsToday': 'Leave added from today. Days that have passed stay as they are.',
  'acceptedOtherNote': 'Accepted. Edit the day yourself to apply it.',
  'refusedNote': 'Refused, with your reason kept.',
  'requestAdded': 'Request added to the list.',
  'badRequestCode': 'That code could not be read',
  'request_swap': 'swap',
  'request_objectionOnDay': 'objection',
  'request_circumstance': 'circumstance',
  'request_leave': 'leave',
  'request_preference': 'preference',
  'request_special': 'request',
  'swapTwoDays': 'The day you give up, and the day you want',
  'dayHeGivesUp': 'Day you give up',
  'dayHeWants': 'Day you want',
  'pickDay': 'Pick a day',
  'givesUp': 'gives up',
  'wants': 'wants',
  'answerCode': "Send him this answer code",
  'answerCodeHint': 'He pastes it in his own screen and sees your answer.',
  'answerFromHead': "Head's answer",
  'pasteAnswer': 'Paste the answer code',
  'answerAccepted': 'Accepted',
  'noAnswerYet': 'No answer from the head of department yet.',
  'answerRefused': 'Refused',
  'doctorView': 'Your month',
  'accountEmail': 'Account email',
  'accountEmailHint': 'The email he signs in with. Empty means he has no account yet.',
  'doctorNoRow': 'This account is not linked to a doctor in the department yet. Ask the head of department to put your email on your row.',
  'doctorNoMonth': 'Your account is linked to your row, but no month has been built for the department yet.',
  'doctorMonthNotApproved': 'The newest month the department built is not approved yet, so it is not shown here as a roster. Ask the head of department to approve it.',
  'openDoctorLink': 'Open a doctor link',
  'doctorLinkHint': 'Paste the link or code your head of department sent you.',
  'open': 'Open',
  'badDoctorLink': 'That link could not be opened',
  'yourNumber': 'Your number',
  'yourDays': 'Your days',
  'askHead': 'Ask the head of department',
  'askSwap': 'Ask for a swap',
  'askLeave': 'Ask for leave',
  'objectShift': 'Object to a shift',
  'whichDay': 'Which day?',
  'leaveRange': 'From which day, to which day?',
  'yourNote': 'Anything to add',
  'makeCode': 'Make the code',
  'yourCode': 'Send this code to your head of department',
  'copy': 'Copy',
  'copied': 'Copied',
  'restDay': 'day off',
  'nothingAssigned': 'nothing assigned yet',
  'leaveNoteShort': 'Your month is under your number because of leave days.',
  'saveDepartment': 'Save department details',
  'departmentSaved': 'Department details saved',
  'tapShiftForNames': 'Tap a shift to see the full names',
  'departmentHint': 'Accident and Emergency',
  'hospitalHint': 'The hospital this department belongs to',
  'nameAndHospitalNeeded': 'The sheet is headed with the hospital and the department, so set both before you print it.',
  'needName': 'The department has no name yet: the sheet is headed with it.',
  'needHospital': 'The hospital is not set yet: the sheet is headed with it.',
  'needNameAndHospital':
      'Neither the department nor its hospital is set yet: the sheet is headed with both.',
  'setDepartmentFirst': 'Name the department and its hospital first',
  'provisional': 'This month was built on this device. Check it before you publish.',
  'builtByEngine': 'Built by the department engine',
  'moveUp': 'Move up',
  'moveDown': 'Move down',
  'provisionalTech': 'Provisional: built offline by the fallback engine, not the real one.',
  'sampleData': 'Sample data - not a real department',
  'fellBackToOffline': 'The engine could not be reached, so this month was built offline and is provisional',
  'overrideReason': 'Reason for approving anyway',
  'overrideReasonRequired': 'The reason is required.',
  'approveAnyway': 'Approve anyway',
  'overridesCarried': 'This month carries overrides',
  'shortPosts': 'Posts nobody fills',
  'ruleBreaches': 'Rules the arrangement breaks',
  'whatNeedsAttention': 'What needs attention',
  'offNumberShort': 'off their number',
  'shortByLeaveShort': 'short because of leave',
  'openShort': 'open',
  'overTheRule': 'Over the rule',
  'overTheRuleShort': 'over the rule',
  'oneMoreThanTheRule': 'one more than the rule',
  'moreThanTheRule': 'more than the rule',
  'rosterHolds': 'shifts the roster holds',
  'rosterOverRule': 'the roster holds',
  'fromDay': 'from',
  'revision': 'Revision',
  'postWord': 'post',
  'leftDepartment': 'left the department',
  'about': 'About this build',
  'aboutLine': 'Resus-Rota. The rules this build enforces are the department rule set, carried inside the app.',
  'appVersion': 'App version',
  'rulesFileHash': 'Rules file hash, as shipped',
  'rulesVersion': 'Rules version',
  'rulesHash': 'Rules hash, this build',
  'rulesDeclaredHash': 'Rules hash, as the document declares',
  'rulesHashMismatch': 'These two do not match. The build carries rules text that hashes differently from the hash on the document, and that needs settling before anyone relies on the number.',
  'builtOn': 'Built',
  'bootToFirstFrame': 'First frame',
  'rulesVersionNote': 'This build enforces rules version {version}, carried inside the app.',
  'noLongerInDepartment': 'is no longer in the department',
  'approveAnywayNote': 'The month is recorded with what is open and why you went ahead. It can be fixed afterwards.',
  'notYetApproved': 'Not yet approved by the head of department',
  'dayOff': 'day off',
  'notBuiltForYou': 'This month has not been built for you yet.',
  'overTheDaysTheRuleAsks': 'more on the days than the rule asks',
  'overrideWhat': 'What was overridden',
  'blocksPublishing': 'waiting for approval',
  'needsReview': 'needs review',
  'nothingShort': 'Nothing is short in this month',

  'pageCountTitle': 'Printing',
  'onePage': 'This prints on one page at your paper size.',
  'pagesBefore': 'This prints on',
  'pages': 'pages at your paper size. The type is not shrunk to fit.',
  'month_1': 'January',
  'month_2': 'February',
  'month_3': 'March',
  'month_4': 'April',
  'month_5': 'May',
  'month_6': 'June',
  'month_7': 'July',
  'month_8': 'August',
  'month_9': 'September',
  'month_10': 'October',
  'month_11': 'November',
  'month_12': 'December',
  'weekday_1': 'Monday',
  'weekday_2': 'Tuesday',
  'weekday_3': 'Wednesday',
  'weekday_4': 'Thursday',
  'weekday_5': 'Friday',
  'weekday_6': 'Saturday',
  'weekday_7': 'Sunday',
  'rotaTab': 'Rota',
  'checkTab': 'Check',
  'everyShift': 'Every shift accounted for',
  'checkClean': 'The month holds',
  'checkShort': 'The month does not hold',
  'checkNothing': 'No rule is reported against this month.',
  // The month's own count, not the department's need: rule 32 makes the
  // month's size the doctors' numbers when they exceed the cover, so a tile
  // called Required read as if the department needed 156 posts. What it
  // counts is the shifts the month holds.
  'required': 'Month shifts',
  'version': 'Version',
  'monthReady': 'Approved and ready to export',
  'guidedBlocked': 'Finish the guided path first: a month is built from your department, not from a default.',
  'guidedPath': 'The guided path',
  'back': 'Back',
  'next': 'Next',
  'confirmStep': 'Keep these numbers',
  'stepConfirmed': 'Confirmed',
  'confirmAllDefaults': 'Keep all the defaults',
  'generateBlockedUnconfirmed': 'Confirm the department\'s steps first - '
      'a number nobody confirmed is not a decision.',
  'stepOf': 'Step',
  'stepHospital': 'The hospital and the weekend',
  'stepCodes': 'The codes and their times',
  'stepCover': 'The cover of each day',
  'stepLimits': 'The limits',
  'stepDoctors': 'The doctors and their leave',
  'importRoster': 'Import an old roster',
  'importReferenceSheet': 'The "{sheet}" sheet is not a shift schedule.',
  'importUnreadableSheet': 'Could not read "{sheet}" as a shift schedule. Check this sheet in Excel or skip it.',
  'importSkipUnreadableSheet': 'Skip this sheet',
  'importWorkbookTooLarge': 'Choose an Excel file smaller than 20 MB.',
  'importReviewWorkbook': 'Review the sheets before saving. Nothing will be approved.',
  'importSaveDrafts': 'Save as draft months',
  'importSaving': 'Saving…',
  'importSaveError': 'Saving did not finish. Check which months were saved before trying again.',
  'importPickPeriod': 'Pick any day in the month this sheet describes',
  'importMissingPeriod': 'Choose the month and year',
  'importLogo': 'Logo from the workbook',
  'importNoLogo': 'No logo',
  'importNoRulesInFile': 'Set your coverage and rules in Department settings before building a new month. The file shows who worked, not what the rules were.',
  'importDepartmentChanged': 'The department changed. Close and try again.',
  'importMonthAlreadySaved': '{department} already has {month} saved. Import will not replace it.',
  'importMonthRepeated': 'Two sheets are selected for {month}. Uncheck one.',
  'importBlanksAreOff': 'Treat empty cells as days off',
  'importMissingCode': 'Identify this code',
  'importMissingDoctor': 'Match this name',
  'importNewShift': 'New shift',
  'importStarts': 'Start (HH:MM)',
  'importEnds': 'End (HH:MM)',
  'importP_dateOutsideImport': 'A date belongs to a different month or could not be read',
  'importP_missingDays': 'The sheet is missing days',
  'importP_duplicateDoctor': 'Two rows point to the same doctor. Match them to different people.',
  'importPickFile': 'Choose the workbook',
  'importSheet': 'Sheet',
  'importHeaderTitle': 'The sheet says',
  'importCodesTitle': 'Codes in the sheet',
  'importCodeKnown': 'the department\'s own code',
  'importCodeFromLegend': 'the sheet\'s legend defines it',
  'importCodeUnknown': 'nothing on the sheet defines it',
  'importAsShift': 'shift',
  'importAsLeave': 'leave',
  'importAsDayOff': 'day off',
  'importAsIgnore': 'not part of the roster',
  'importAsUndecided': 'decide',
  'importNamesTitle': 'Names on the sheet',
  'importNotInDepartment': 'not in the department',
  'importCoverTitle': 'Cover the sheet holds',
  'importRule': 'rule',
  'importSheetNumber': 'the sheet says',
  'importCounted': 'counted',
  'importOpen': 'Open as a draft month',
  'importSheetAmbiguous':
      '{count} tabs in this file name this month. Choose the right tab before opening the month.',
  'importNeedDecisions': 'Decide every code and every name first',
  'importFileError': 'The file could not be opened as a workbook.',
  'importProblems': 'What stops this sheet',
  'importWarnings': 'Look at this',
  'importLeaveFound': 'Leave found in the sheet',
  'importOpened': 'The month is open as a draft from the sheet',
  'importShiftsWord': 'shifts',
  'importP_noTable': 'No row of day headers was found, so this sheet is not a roster grid.',
  'importP_dayOutsideMonth': 'A day column falls outside this month and was left out.',
  'importP_noDayNumbers': 'The sheet carries no day numbers and its day columns do not match the month.',
  'importP_dayRepeated': 'A day appears in two columns.',
  'importP_noRows': 'The headers were found but no doctor rows under them.',
  'importP_headerHospital': 'The sheet\'s header does not name this hospital.',
  'importP_headerYear': 'The sheet names another year than the one being built.',
  'departmentSettings': 'Department settings',
  'departmentSettingsHint': 'Codes, cover, limits, doctors, leave types and signatures',
  'rotaDoctorHeader': 'Doctor',
  'rotaTotal': 'TOTAL',
  'exportCoverLine': 'cover {per} a day · {filled} of {needed} core shifts placed',
  'rotaCore': 'CORE',
  'rotaGrid': 'Grid',
  'rotaWeek': 'Week',
  'rotaDay': 'Day',
  'rotaDoctor': 'Doctor',
  'rotaCode': 'Code',
  'rotaNotApproved': '{month} is not approved yet.',
  'rotaNotApprovedBody': 'The rota appears here once the month is approved. Approve it in Month, or use the arrows above to open a month that is already approved.',
  'rotaThisMonth': 'THIS MONTH',
  'rotaCoreRule': 'cover {n} a day',
  'rotaDaysShort': 'days short of the cover you set',
  // Rule 51: a month that could not be solved is reported short by the least
  // number of shifts AND says what blocked the solution - rest, blocks, or no
  // eligible day. The old line named the shortfall and stopped, which is half
  // of what the rule asks for.
  'monthShort': 'This month is short by {n} shifts.',
  'monthShortSeveralAttempts': 'this month took several attempts',
  'monthShortBlocked': 'What blocked the solution: {list}.',
  'blockerRest': 'rest',
  'blockerBlocks': 'blocks',
  'blockerNoDay': 'no eligible day',
  'blockerFree': 'an eligible doctor was free',
  // Rule 73: the head's amendment of an approved leave, and the doctor sending
  // a returned request again. Both were store methods with no door on screen.
  'monthCardExpand': 'Show the month\'s numbers',
  'monthCardCollapse': 'Fold the month\'s numbers',
  'checkReportedOnly':
      'Reported, not refused: rule 37\'s ceilings are measured and said, and a month is never made short for them.',
  'refresh': 'Refresh',
  'refreshed': 'Read again from this device.',
  'approveWhyClosed':
      'This month is closed: approved by {by} on {at}. It cannot be approved twice.',
  'amendLeave': 'Amend the leave',
  'amendLeaveHint':
      'The leave was approved. Changing it keeps the old range and writes this change as its own record, with its date and your reason.',
  'fromDate': 'From (yyyy-mm-dd)',
  'toDate': 'To (yyyy-mm-dd)',
  'amendReason': 'Why it changed',
  'amendSaved': 'The leave was amended and the months it covers were updated.',
  'amendRefused': 'Not saved: the range or the reason was refused.',
  'editAndResend': 'Change it and send again',
  'resendHint': 'Change the dates, say what changed, and send it back to the head.',
  // 26 December 2026: the figure counts CORE posts, and the bare word
  // "placed" read as every shift in the month. The line says core.
  'rotaCoreFilledLine':
      '{filled} core shifts placed · the cover needs {needed}',
  'rotaShortOn': 'short on {detail}',
  'rotaDoctorsUnder': 'doctors under their own number',
  'rotaDayShortOne': 'day short of the cover you set',
  'rotaDoctorUnderOne': 'doctor under his own number',
  'rotaDoctorAtOne': 'doctor exactly at his number',
  'rotaDoctorsAt': 'doctors exactly at their number',
  'rotaNoneOver': 'none over',
  'rotaEachAt': 'each one reads his number in the totals column',
  'rotaPullUp': 'Pull up for capacity',
  'rotaWeekFilled': 'core shifts filled',
  'rotaWeekFilledOf': 'of {needed} the core needs',
  'rotaWeekShort': 'days short of a core code',
  'rotaWeekShortOf': 'of {days} in this week',
  'rotaNobody': 'nobody on this shift',
  'rotaNoHours': 'no hours',
  'rotaOff': 'off',
  'rotaShiftsWorked': 'shifts worked',
  'rotaNights': 'nights',
  'rotaDaysOff': 'days off',
  'rotaSupervision': '{n} supervision',
  'rotaOfShifts': '{worked} of {number} shifts',
  'rotaShortOfNumber': '{n} short of his number',
  'rotaOverNumber': '{n} over his number',
  'rotaAtNumber': 'at his number',
  // Item 50: the screens that used to carry their own bilingual pair. A sentence
  // a reader sees lives in these maps, not in the screen, so the audit can see
  // it (plan, 22 December 2026, section 3).
  'firstRunQuestion': 'How would you like to start?',
  'firstRunBackupTitle': 'I have a backup',
  'firstRunBackupBody': 'Restore your departments and months.',
  'firstRunImportTitle': 'I have an old roster file',
  'firstRunImportBody': 'Import an existing roster.',
  'firstRunFreshTitle': 'Start from scratch',
  'firstRunFreshBody': 'Set up your first department.',
  'backupRestoreTitle': 'Backup & restore',
  'backupDownloadStarted': 'Download started: {name}',
  'backupSavedAs': 'Backup saved: {name}',
  'backupSaveFailed': 'Could not save the backup. No data changed.',
  'backupNotValid':
      'This is not a readable full Resus-Rota backup. No data changed.',
  'backupOpenFailed': 'Could not open the file. No data changed.',
  'backupReplaceTitle': 'Replace data on this device?',
  'backupReplaceBody':
      'The selected backup will replace all current departments, months, requests, and settings. Anything not in the file will be removed.',
  'backupReplaceAction': 'Replace and restore',
  'backupRestored': 'Backup restored.',
  'backupStale': 'Device data changed. Choose the file again to review it.',
  'backupRollbackFailed':
      'Could not finish restoring or recover the saved copy. Keep this app open and download a backup of the data still on screen before closing it.',
  'backupRestoreFailed': 'Could not restore. Your current data is unchanged.',
  'backupIntro':
      'Save all departments, months and settings in one file. It contains staff data. Keep it somewhere private.',
  'backupSaveAction': 'Save backup',
  'backupChooseAction': 'Choose a backup file',
  'backupReviewAction': 'Review replacement',
  'backupFrom': 'Backup from {date}',
  'backupInThisFile': 'In this file',
  'backupNoMonths': 'No saved months',
  'backupOnDeviceNow': 'On this device now (will be replaced)',
  'backupWillReplace': 'Current data and settings will be replaced, not merged.',
  'backupDiscardsDraft': 'The open unsaved draft will also be discarded.',
  'backupCounts':
      'Departments: {departments} · Months: {months}\nRequests: {requests} · Settings versions: {settings}',
  'listSeparator': ', ',
  'languageEnglish': 'English',
  'languageArabic': 'العربية',
  'leftOn': 'left {date}',
  'nightWord': 'night',
  'accountsTitle': 'Accounts',
  'accountsDemo': 'Accounts (demo)',
  'accountsDemoHint': 'Sign-in on an invented department. It does not touch your months.',
  'accountsDemoBanner': 'A demo section on an invented department. Nothing here reads or changes a month.',
  'accountsNoAddress': 'No accounts address is set in this build. Build with --dart-define=ACCOUNTS_URL=https://... to reach the service.',
  'accountsEmail': 'Email',
  'accountsPassword': 'Password',
  'accountsSignIn': 'Sign in',
  'accountsSignOut': 'Sign out',
  'accountsCreateHead': 'Create the department and its head',
  'accountsCreateHeadHint': 'The first account of a department is its head. The email and the password above are the ones used.',
  'accountsDepartmentName': 'Department name',
  'accountsSignedIn': 'Signed in',
  'accountsDepartmentValue': 'Department: {name}',
  'accountsRoleValue': 'Role: {role}',
  'accountsRoleHead': 'head',
  'accountsRoleDoctor': 'doctor',
  'accountsSessionEnds': 'The session ends {when}',
  'accountsInviteTitle': 'Invite a doctor',
  'accountsDoctorId': 'Doctor id (optional)',
  'accountsInvite': 'Make an invite link',
  'accountsInviteLink': 'Invite link',
  'accountsInviteOnce': 'The link is shown once. The service keeps only its hash.',
  'accountsInviteNotYet': 'The doctor opens it to set a password, up to {when}. That page is the next step and is not in this build yet.',
  'accountsBusy': 'Working...',
  'accountsWrong': 'Email or password is wrong',
  'accountsExpired': 'The session has ended. Sign in again.',
};

const Map<String, String> _ar = {
  // The product name stays Latin in both languages: the brand is not translated.
  'appTitle': 'Resus-Rota',
  'tagline': 'جداول الشيفتات لأقسام المستشفيات',
  'home': 'الرئيسية',
  'setup': 'إعداد القسم',
  'month': 'الشهر',
  'openMonth': 'افتح الشهر',
  'settings': 'الإعدادات',
  'appSettings': 'إعدادات التطبيق',
  'aboveTheMinimum': 'الشهر فيه {n} شيفت زيادة عن الحد الأدنى.',
  'belowTheMinimum': 'الشهر أقل من الحد الأدنى بـ {n} شيفت.',
  'theArithmetic': 'الحساب',
  'requestsNeedApproval': '{n} طلبات تحتاج موافقتك',
  'leftHoursMinutes': 'باقي {h} ساعات و{m} دقايق',
  'leftMinutes': 'باقي {m} دقيقة',
  'inMinutes': 'بعد {m} دقيقة',
  'workedDaysInRow': '{name} عمل {n} أيام متتالية.',
  'fourthNight': '{name} في ليلته الرابعة.',
  'onLeaveToday': 'في إجازة اليوم: {names}.',
  'leaveTouchesApproved': 'الإجازة دي بتقع على شهر معتمد: {months}. الشهر بيفضل معتمد، وبقى مختلف عن اللي اتوقّع.',
  'backTomorrow': 'يعودون غداً: {names}.',
  'nextSevenDays': 'الأيام السبعة القادمة',
  'language': 'اللغة',
  'theme': 'المظهر',
  'cancel': 'إلغاء',
  'deleteDoctor': 'حذف هذا الطبيب؟',
  'deleteShift': 'حذف رمز الشيفت هذا؟',
  'deleteShiftBody': 'سيُزال الرمز {code} من القسم، وتفقد الأيام التي تطلبه هذا المنصب.',
  'deleteDoctorBody': 'سيُزال {name} من القسم. أيامه في الشهور المبنية لا تتغير.',
  'thisDoctor': 'هذا الطبيب',
  'save': 'حفظ',
  'add': 'إضافة',
  'delete': 'حذف',
  'edit': 'تعديل',
  'editShiftType': 'نوع الشيفت',
  'editEveryCode': 'كل أنواع الشيفتات في القسم',
  'editDoctor': 'الطبيب',
  'editFits': 'مطابق لإعداده',
  'editOpenValue': 'من غير طبيب',
  'editApprovedHeadsOnly': 'شهر معتمد · رئيس القسم بس',
  'editWillBeMarked': 'الخلية هتتعلَّم إنها اتعدلت.',
  'editYourShiftHead': 'شيفتك · رئيس القسم بيوافق',
  'editApprovedHeadApproves': 'شهر معتمد · رئيس القسم بيوافق',
  'editSendOnly': 'تبعت التغيير، ورئيس القسم يعتمده.',
  'editSendToHead': 'ابعتها لرئيس القسم',
  'editSwapColleague': 'تبديل · {name} يوافق الأول',
  'editSwapBody': 'الزميل يوافق، وبعدها رئيس القسم.',
  'editAskColleague': 'اطلب من {name}',
  'editNotYours': 'رئيس القسم بس بيغيّر الخلية دي.',
  'editRequestSent': 'اتبعتت. عند رئيس القسم.',
  'editSwapSent': 'اتبعتت. {name} يرد الأول، وبعدها رئيس القسم.',
  'editGivesHis': 'شيفته',
  'editCodeAndNote': '{code} · {note}',
  'editTakesHis': 'شيفته',
  'edited': 'اتعدلت',
  'editNotAllowed': 'ليس من شيفتاته المسموحة. سيُنبَّه عليه في الفحص.',
  'editOnLeave': 'في إجازة ذلك اليوم. سيُنبَّه عليه في الفحص.',
  'editWeekend': 'لا يعمل في نهاية الأسبوع. سيُنبَّه عليه في الفحص.',
  'editWeekday': 'ليس من أيامه المسموحة. سيُنبَّه عليه في الفحص.',
  'allowedWeekdays': 'أيام الأسبوع المسموحة',
  'allowedWeekdaysHint': 'مفيش اختيار = كل الأيام.',
  'done': 'تم',
  'department': 'القسم',
  'departmentTab': 'القسم',
  'unnamedDepartment': 'قسم بلا اسم',
  'newDepartment': 'قسم جديد',
  'newDepartmentHint': 'قسم تاني من الأول، من غير حاجة موروثة',
  'hospital': 'المستشفى',
  'shifts': 'أكواد الشيفتات',
  'coverage': 'التغطية اليومية',
  'dayCover': 'يوم بتغطية خاصة',
  'dayCoverNote': 'تغطية اليوم في أيام الأسبوع هي الأصل. اليوم الذي تحدده هنا يستخدم تغطيته الخاصة، وباقي أيام الأسبوع تبقى كما هي.',
  'dayCoverNone': 'لا يوجد يوم بتغطية خاصة هذا الشهر.',
  'dayCoverAdd': 'حدد يوماً',
  'rules': 'القواعد',
  'doctors': 'الأطباء',
  'total': 'الإجمالي',
  'analysisTable': 'جدول التحليل',
  'generate': 'توليد الشهر',
  'generating': 'جارٍ بناء الشهر',
  'generateFailed': 'لم يتم بناء الشهر',
  'generateTooLong': 'استغرق بناء الشهر وقتًا طويلًا فأُوقف. لم يُحفظ شيء.',
  'generateBackgrounded': 'توقف البناء لأن الجوال انتقل إلى الخلفية. لم يُحفظ شيء.',
  'generateUnproven': 'لم يُثبت الشهر، فلم يُحفظ. أعد بناءه.',
  'generatingBody': 'يُبنى الجدول على هذا الجهاز، دون اتصال. القسم الكبير يحتاج وقتًا أطول.',
  'generateProgressOf': '{done} من {total}',
  'generateOfCeiling': 'من',
  'generateStage': 'المرحلة',
  'generateCoverage': 'التغطية {done} من {total}',
  'stage_hardSet': 'التغطية',
  'stage_numbers': 'الأرقام',
  'stage_otherHardRules': 'باقي القواعد الصارمة',
  'stage_largestDeviation': 'أوسع فرق',
  'stage_totalDeviation': 'مجموع الفروق',
  'stage_gathering': 'التجميع',
  'stage_preferences': 'التفضيلات',
  'generateProgressLabel': 'المحاولات المنفَّذة',
  'generateCancelled': 'تم الإيقاف. لم يُحفظ أي شهر.',
  'numberBeyondTitle': 'أرقام لا تحملها أيام الشهر',
  'numberBeyondLine': '{name}: الرقم {number}، والأيام المتاحة {days}، وأقصى ممكن {max}',
  'numbersBeyondTotal': 'مجموع الأرقام {numbers}، والأيام تحمل {days}',
  'numberBeyondBody': 'سيُبنى الشهر بالأرقام كما هي، وسينتهي ناقصًا بمقدار ما لا تحمله الأيام.',
  'continueAnyway': 'ابنِ على أي حال',
  'generatingBodyServer': 'يُبنى الشهر على الخادم. القسم الكبير يحتاج وقتًا أطول.',
  'solvedOnDevice': 'حُلّ هذا الشهر على هذا الجوال، دون أي خادم.',
  'stop': 'إيقاف',
  'regenerate': 'إعادة التوليد',
  'monthLockedTitle': 'هذا الشهر معتمد',
  'notInThisMonth': 'انضموا بعد بناء هذا الشهر ولا شيء لهم فيه. أعد توليد الشهر ليشملهم.',
  'rule44Line': '{doctor}: عنده أكتر من مقطع واحد من نفس عائلة الشيفتات هذا الشهر ({count} مقاطع). القاعدة 44 تُبلَّغ ولا تمنع: الشهر يتُبنى ويُعتمد عادي.',
  'monthNotBuilt': 'الشهر لسه ما اتبناش، فمفيش أرقام بناء تتقال.',
  'monthNumbers': 'أرقام هذا الشهر',
  'surplusLine': '{posts} بوست مطلوب من القسم \u00b7 {surplus} فايض موزّع',
  'importedMonth': 'شهر مستورد من ملف',
  'monthLockedBody': 'الشهر المعتمد مقفول ولا يُبنى من جديد. أرجعه إلى مسودة من شاشة الشهر إن كان لابد أن يتغير، أو ابنِ شهرًا آخر.',
  'export': 'تصدير',
  'exportCsv': 'ملف جدول (CSV)',
  'totalsCsv': 'الإجماليات',
  'exportHtml': 'صفحة للطباعة',
  'emptyTitle': 'ابدأ بإعداد قسمك',
  'emptyBody': 'أضف أكواد الشيفتات، والمطلوب في كل يوم، والقواعد، والأطباء. يُولَّد الشهر من هذا الإعداد.',
  'startSetup': 'ابدأ الإعداد',
  'noConfig': 'لا يوجد قسم بعد',
  'name': 'الاسم',
  'code': 'الكود',
  'start': 'البداية',
  'end': 'النهاية',
  'targetShifts': 'عدد الشيفتات في الشهر',
  'allowedShifts': 'الشيفتات المسموحة',
  'preferredShifts': 'الشيفتات المفضلة',
  'unavailable': 'الإجازات والأيام غير المتاحة',
  'worksWeekends': 'يعمل في نهاية الأسبوع',
  'builtOffline': 'بُني على هذا الجهاز دون إنترنت بمحرّك الاحتياط، وهو مؤقت.',
  'startDate': 'تاريخ بداية العقد',
  'startDateHint': 'سنة-شهر-يوم، واتركه فارغًا لو موجود من أول الشهر',
  'leftDate': 'تاريخ نهاية العقد',
  'leftDateHint': 'سنة-شهر-يوم، واتركه فارغًا لو مستمر',
  'leftDateBad': 'تاريخ النهاية ده مش مقروء. اكتبه سنة-شهر-يوم.',
  'targetProratedNote':
      'نصيبه في الشهر بيتحسب بنسبة أيام عقده من أيام الشهر.',
  'startDateBad': 'اكتب التاريخ بالشكل 2027-02-15',
  'recordAbsence': 'تسجيل غياب',
  'absence': 'غياب',
  'absenceFrom': 'غائب من',
  'absenceTo': 'إلى، واتركه فارغًا لآخر الشهر',
  'absenceReason': 'السبب',
  'absenceBad': 'اكتب التاريخ بالشكل 2027-02-10',
  'absenceSaved': 'تم تسجيل الغياب. أعد بناء الشهر لتطبيقه.',
  'absenceLine': 'غياب',
  'toEndOfMonth': 'لآخر الشهر',
  'changeAddShift': 'شفت زيادة لـ{doctor} يغطي {date} · {code}',
  'changeAllowCode': 'السماح لـ{doctor} بشفت {code} يغطي {date}',
  'changeLowerCover': '{date} · {code} مفيش حد ياخده: منصب أقل في اليوم ده',
  'pins': 'شيفتات ثابتة',
  'addShift': 'إضافة شيفت',
  'addDoctor': 'إضافة طبيب',
  'doctorNeedsName': 'اكتب اسم الطبيب.',
  'doctorNeedsShift': 'اختر شيفتًا واحدًا على الأقل يعمل عليه.',
  'shiftCode': 'كود الشيفت',
  'role': 'الدرجة',
  'maxConsecutiveShifts': 'أقصى أيام متتالية',
  'searchBudgetMinutes': 'حد البحث (دقائق)',
  'searchBudgetAttempts': 'عدد المحاولات المسموح',
  'emptyPostPriority': 'البوستات اللي تفضل فاضية الأول',
  'emptyPostPriorityHint':
      'لما الشهر ما يقدرش يغطي كل البوستات، اللي فوق بيفضل فاضي الأول. أي كود مش مذكور هنا بيجي بعد كل الأكواد المذكورة.',
  'emptyPostPriorityNone': 'مفيش ترتيب لحد الآن: الليالي آخر حاجة تفضل فاضية.',
  'maxConsecutiveNights': 'أقصى ليالٍ متتالية',
  'minRestHours': 'الراحة بين الشيفتات (ساعات)',
  'noBackward': 'ممنوع بداية أبكر في اليوم التالي بدون يوم راحة',
  'targetTolerance': 'الفرق المسموح عن العدد',
  'blockTarget': 'طول الكتلة المفضل لنفس الشيفت',
  'weekendDays': 'أيام نهاية الأسبوع',
  'coverArithmetic': 'هذه التغطية تطلب {posts} بوستًا في {month}، ونصاب الأطباء {owed} شيفت.',
  'coverSurplusGap': 'إذن الزيادة {extra} ستذهب إلى الأيام الأقل تغطية إلا إذا قبِل أحد الأكواد أدناه زيادة أولًا.',
  'coverSurplusGapOne': 'إذن الشيفت الزائد الواحد سيذهب إلى الأيام الأقل تغطية إلا إذا قبِل أحد الأكواد أدناه زيادة أولًا.',
  'postsPerWeek': 'شيفتات الأسبوع',
  'doctorsCount': 'الأطباء',
  'filled': 'مكتمل',
  'unfilled': 'ناقص',
  'number': 'الرقم',
  'breaches': 'مخالفات القواعد',
  'noBreaches': 'لا توجد مخالفات',
  'notGenerated': 'لم يتم التوليد بعد',
  'allShifts': 'كل الشيفتات',
  'capacityWarning': 'نصاب الأطباء {owed} شيفت مقابل تغطية {cover}. الزيادة {extra} ستذهب إلى الأيام الأقل تغطية إلا إذا قبِل أحد الأكواد زيادة أولًا.',
  'generateHint': 'يُولَّد الشهر من إعداد القسم، دون إنترنت.',
  'monthNotGenerated': '{month} لم يُولَّد بعد.',
  'generateAction': 'توليد',
  'generateBlockedNoDepartment': '{month} لا يمكن توليده بعد: لا يوجد قسم مُعدّ.',
  'generateBlockedNoDoctors': '{month} لا يمكن توليده بعد: القسم ليس فيه أطباء.',
  'generateBlockedNoCover': '{month} لا يمكن توليده بعد: لم تُحدَّد تغطية.',
  'generateDone': 'تم توليد الشهر.',
  'openSettings': 'افتح الإعدادات',
  'coveredNeeded': 'المغطى / المطلوب',
  'builtOnServer': 'بُني على محرّك الخادم ({engine}).',
  'guidedMode': 'المسار الموجَّه',
  'advancedMode': 'كل الإعدادات',
  'nightWindow': 'نافذة الليل',
  'nightWindowHint': 'الليل هو أي شيفت يبدأ في هذا الوقت أو بعده.',
  'nightWindowUnset':
      'لم تُحدَّد بعد: يُستخدم الافتراضي 18:00 كبداية ليل. أكِّدها ليكون عدّ الليل '
          'خاصًّا بقسمك.',
  'nightStartsAt': 'يبدأ الليل عند',
  'nightWindowAsk':
      'الليل يبدأ 18:00، وهو الافتراضي. أكِّده أو غيِّره، ويُبنى الشهر به.',
  'confirmNightWindow': 'ابنِ الشهر بهذه النافذة',
  'overtimeAcceptPercent': 'العمل الإضافي: نسبة من يقبله',
  'overtimeDays': 'أيام العمل الإضافي',
  'overtimeDaysHint':
      'الأيام التي يجوز أن يذهب إليها شيفت العمل الإضافي. اتركها فارغة ليُعمل '
          'بحد كل طبيب.',
  'noOvertimeDays': 'لا أيام محددة: يُعمل بحد كل طبيب.',
  'addOvertimeDay': 'أضف يومًا',
  'leaveHint': 'اضغط على اليوم لتسجيل إجازة',
  'warning': 'راجع',
  'emptyCell': 'مفتوح',
  'exported': 'تم حفظ الملف',
  'downloaded': 'تم التنزيل',
  'exportFailed': 'فشل التصدير',
  'sentToPrinter': 'أُرسل إلى الطابعة',
  'settingsHint': 'يُطبَّق المظهر واللغة على جميع الشاشات.',
  'pickTheme': 'اختر المظهر',
  'paletteRoles': 'الخلفية، السطح، الأساسي، اللون المميز، التحذير',
  'sampleGrid': 'معاينة الجدول',
  'saved': 'تم الحفظ',
  'today': 'اليوم',
  'todayNoMonth': 'لم يُبنَ شهر اليوم بعد.',
  'todayDraftMonth': '{month} مسودة.',
  'todayNoPosts': 'لا شيفتات لهذا اليوم.',
  'editSavedRecorded': 'تم الحفظ. سيُسجَّل هذا عند الاعتماد: ',
  'ended': 'خلص',
  'ruleWarning': 'قاعدة {n} — {name}: {detail}',
  'editNoOwner': 'الشهر ده معتمد ومفيش حساب بيملك القسم، فأي حد ماسك التطبيق يقدر يعدّله. اربط القسم بحساب عشان الباب ده يتقفل.',
  'draft': 'مسودة',
  'savedDraft': 'محفوظ وقابل للتعديل',
  'inReview': 'اتبعت للدكاترة، ومستني ردودهم',
  'reviewSentOn': 'اتبعت في',
  'reviewDueBy': 'آخر ميعاد للردود',
  'reviewOf': 'من',
  'reviewAnswered': 'ردّوا',
  'reviewNotYetAnswered': 'لسه ما ردّوش:',
  'reviewEveryoneAnswered': 'الكل ردّ.',
  'forceTitle': 'اعتماد رغم اعتراض',
  'forceBody': 'فيه دكتور اعترض، فالشهر ده مش هيتقفل لوحده. الاعتماد دلوقتي بيسجّل '
      'إنك قررت رغم الاعتراض.',
  'forceReason': 'سبب الاعتماد رغم الاعتراض',
  'forceConfirm': 'اعتمد وسجّل',
  'forceAction': 'اعتماد رغم الاعتراض',
  'deemedApproved': 'معتمد بالسكوت — مفيش اعتراض قبل ما النافذة تقفل',
  'allAnsweredApproved': 'معتمد — الكل ردّ',
  'forcedApproved': 'معتمد رغم اعتراض',
  'reviewClosedOn': 'اتقفل في',
  'neverAnswered': 'ما ردّوش خالص:',
  'forcedByLabel': 'اعتمده رغم الاعتراض',
  'forceReasonLabel': 'السبب:',
  'approved': 'معتمد',
  'approve': 'اعتماد',
  'savedStillEditable': 'محفوظ، وقابل للتعديل',
  'deleteMonth': 'حذف هذا الشهر',
  'deleteMonthDone': '{month} اتحذف.',
  'deleteMonthBody': 'حذف {month}؟ أيامه هتتشال معاه. القسم والدكاترة وكل شهر '
      'تاني ما بيتلمسوش.',
  'deleteMonthApprovedBody': 'حذف {month}؟ الشهر ده معتمد، وحذفه بيشيل الورقة '
      'المعتمدة اللي القسم وقّعها. القسم والدكاترة وكل شهر تاني ما بيتلمسوش.',
  'revertToDraft': 'إرجاع إلى مسودة',
  'saveMonth': 'حفظ',
  'approvedBy': 'اعتمده',
  'lockedHint': 'هذا الشهر معتمد ومقفول: يُطبع ويُصدَّر، ثم ينتقل العمل إلى الشهر التالي.',
  'exportNeedsApproval': 'اعتمد الشهر قبل الطباعة أو التصدير',
  'previousVersion': 'صُدِّر ملف من نسخة سابقة من هذا الشهر.',
  'shiftsFilled': 'شيفت مكتمل',
  'of': 'من',
  'everyoneOnNumber': 'كل طبيب على عدده',
  'coverStillOpen': 'بوست تغطية لسه مفتوح',
  'offNumber': 'خارج العدد',
  'breachCount': 'مخالفات',
  'week': 'الأسبوع',
  'gridHint': 'اضغط على أي شيفت لعرض الأسماء كاملة.',
  'onDuty': 'المناوبون',
  'builtWithSettings': 'بُني بإعدادات',
  'builtWithSettingsUnknown':
      'بُني قبل أن يحفظ الشهر إعداداته، فيُحكم عليه بالإعدادات الحالية',
  'grid': 'شبكة',
  'list': 'قائمة',
  'weekday_short_1': 'الاثنين',
  'weekday_short_2': 'الثلاثاء',
  'weekday_short_3': 'الأربعاء',
  'weekday_short_4': 'الخميس',
  'weekday_short_5': 'الجمعة',
  'weekday_short_6': 'السبت',
  'weekday_short_7': 'الأحد',
  'weekday_letter_1': 'ن',
  'weekday_letter_2': 'ث',
  'weekday_letter_3': 'ر',
  'weekday_letter_4': 'خ',
  'weekday_letter_5': 'ج',
  'weekday_letter_6': 'س',
  'weekday_letter_7': 'ح',
  'note_unfilledDay': 'بدون تغطية في يوم',
  'note_ceiling': 'مقابل حد',
  'note_shortfall': 'التغطية ناقصة',
  'note_surplusPlaced': 'شيفتات إضافية وُزّعت',
  'note_surplusNoDistributableCode':
      'مفيش كود شيفت معلّم «قابل للتوزيع في حالة الوفرة»، فالفايض مش هيتحط',
  'note_surplusUnplaced':
      'الأنصبة دفعت تمن البوستات دي ومفيش يوم قدر ياخدها',
  'note_coverShortBesideSurplus':
      'بوستات تغطية مفتوحة والشهر فيه بوستات فايض',
  'note_shortOfNumbers': 'شيفتات دفعها رقم الطبيب ولم يجد لها يومًا',
  'note_surplusFairness': 'شيفتات إضافية وُزّعت بترتيب العدل',
  'note_overPosts': 'مناصب فوق القاعدة',
  'note_overTarget': 'فوق رقمه',
  'note_overtimeGap': 'عمل إضافي ما زال ناقصًا',
  'note_overtimePlaced': 'عمل إضافي وُزّع',
  'note_overtimeUnfilled': 'مناصب عمل إضافي بلا طبيب',
  'note_overtimeRefused': 'عمل إضافي مرفوض',
  'note_overtimeLastResort': 'عمل إضافي لبلوغ التغطية',
  'note_overtimeWithoutShortfall': 'فوق الأرقام دون نقص في التغطية',
  'note_unfilledPost': 'منصب بلا طبيب',
  'measure_blocks': 'كتل',
  'measure_singleDayBlocks': 'كتل من يوم واحد',
  'measure_familySwitches': 'تنقلات بين العائلات',
  'measure_blockLength': 'أطول كتلة بالأيام',
  'measure_daysOffInRow': 'أيام راحة متتالية',
  'cap': 'الحد',
  'exportDate': 'التاريخ',
  'exportDay': 'اليوم',
  'exportPost': 'شيفت',
  'exportDoctor': 'الطبيب',
  'exportShifts': 'الشيفتات',
  'exportNumber': 'العدد',
  'exportDifference': 'الفرق',
  'exportTotals': 'الإجمالي',
  'exportNo': 'رقم',
  'exportRotaTitle': 'جدول المناوبات لشهر',
  'exportLegend': 'الرموز:',
  'coveredShifts': 'المغطاة',
  'sendToDoctors': 'ابعت للدكاترة',
  'sendToCount': 'هيتبعت لعدد الدكاترة:',
  'sendWindow': 'عندهم كام ساعة يردّوا:',
  'send': 'ابعت',
  'hours': 'ساعة',
  'sendNobodyYet': 'محدش يقدر يردّ لسه: جانب الدكتور مش في البيلد ده، '
      'فالشهر هيستنى ومحدش قادر يرد.',
  'sendRefusedApproved': 'الشهر المعتمد مايتبعتش للمراجعة.',
  'sendRefusedAlreadySent': 'الشهر ده عند الدكاترة بالفعل.',
  'sendRefusedNoDoctors': 'مفيش دكتور ليه رقم في الشهر ده، فمفيش حد يتسأل.',
  'exportContact': 'أرقام التواصل',
  'exportOnLeave': 'الأطباء في إجازة',
  'exportFrom': 'من',
  'exportTo': 'إلى',
  'exportType': 'النوع',
  'exportPage': 'صفحة',
  'exportOf': 'من',
  'capacity': 'السعة',
  'requirement': 'المطلوب',
  'surplus': 'زيادة',
  'numbersAbovePosts': 'أعداد الأطباء تزيد على الشيفتات بـ',
  'numbersAbovePostsHead': 'أعداد الأطباء تزيد',
  'moreThanItCanCarry': 'على تغطية القاعدة',
  'surplusNotPlaced': 'بوست زيادة لم يُوضع',
  'surplusRanOutAt': 'انتهت الزيادة عند الصف',
  'numbersUnmetHead': 'ولا يستطيع الشهر تغطية',
  'numbersUnmetTail': 'من تلك الأعداد: اليوم يستقبل على الأكثر ما تسمح به اللوحة',
  'numbersTotal': 'مجموع الأعداد',
  'againstPosts': 'مقابل',
  'cannotReach': 'لن يصلوا إلى عددهم',
  'postsAboveNumbers': 'الشيفتات تزيد على أعداد الأطباء بـ',
  'shortfall': 'عجز',
  'planBalanced': 'التغطية والأعداد متساويتان',
  'lookBackDays': 'أيام تُقرأ من الشهر السابق',
  'dataSection': 'بياناتك',
  'dataSectionHint': 'تصفيران. كل واحد يكتب نسخة احتياطية لما يحذفه أولًا.',
  'clearRosters': 'حذف الجداول',
  'clearRostersWhat': 'هذا يحذف كل شهر وكل جدول، لكل الأقسام:',
  'clearRostersKeeps': 'ويبقي الأطباء وأنواع الشيفتات والإعدادات.',
  'clearRostersDone': 'تم حذف كل الشهور والجداول',
  'factoryReset': 'تصفير المصنع',
  'factoryResetWhat': 'هذا يحذف كل شيء ويعيد التطبيق كما خرج من المصنع:',
  'settingsToo': 'إعداداتك: اللغة والثيم والقواعد والأكواد',
  'noUndo': 'لا رجوع بعد هذا. الملف الاحتياطي هو النسخة الوحيدة بعدها.',
  'backupFirst':
      'تُكتب نسخة احتياطية بكل ما سيُحذف أولًا. وإن لم تُكتب، لا يُحذف شيء.',
  'backupSaved': 'حُفظت النسخة الاحتياطية',
  'backupFailed': 'لم تُكتب النسخة الاحتياطية، فلم يُحذف شيء.',
  'factoryResetDone': 'التطبيق عاد كما خرج من المصنع',
  'typeToConfirm': 'اكتب {word} للتأكيد',
  'confirmWord': 'تصفير',
  'surplusOrder': 'ترتيب الزيادة',
  'surplusOrderHint':
      'الأزواج المذكورة هنا تأخذ الزيادة أولًا بهذا الترتيب، وما ليس مذكورًا يأخذ '
          'ما يتبقى بعدها. وبدون قائمة تذهب الزيادة إلى الأقل تغطية. ولا يوجد '
          'تحكم بالاستبعاد: اليوم الذي يجب ألا يأخذ شيئًا يُترك في آخر القائمة.',
  'surplusOrderNone': 'لا ترتيب محدد: تذهب الزيادة إلى الأيام الأقل تغطية.',
  'surplusNoDistributable':
      'لا يوجد شيفت محدد لقبول الزيادة. حدده من كود الشيفت أولًا.',
  'distributable': 'يقبل زيادة',
  'distributableHint': 'مفتوح: الشيفت ممكن يحمل بوست زائد عند وجود ما يُوزَّع.',
  'distributableOffHint':
      'مقفول: الزيادة مش بتتحط والأطباء ممكن يخلصوا تحت نصابهم.',
  'addRow': 'إضافة',
  'weekStart': 'يبدأ الأسبوع يوم',
  'weekStartHint': 'اليوم الذي يبدأ به الجدول وعناوين الأسابيع.',
  'remove': 'إزالة',
  'blockCeilings': 'حدود الكتل (تُعرض ولا تُفرض)',
  'maxBlocks': 'أقصى عدد كتل',
  'maxSingleDayBlocks': 'أقصى كتل من يوم واحد',
  'maxFamilySwitches': 'أقصى تنقلات بين العائلات',
  'blockMaxDays': 'أطول كتلة بالأيام',
  'daysOffRules': 'أيام الراحة',
  'notSet': 'غير محدد',
  'daysOffPerLongBlock': 'راحة بعد كتلة طويلة',
  'daysOffPerShortBlock': 'راحة بعد كتلة قصيرة',
  'daysOffBlockThreshold': 'الكتلة الطويلة من، أيام',
  'maxDaysOffInRow': 'أقصى أيام راحة متتالية',
  'hospitalLogo': 'شعار المستشفى',
  'chooseImage': 'اختر صورة',
  'removeLogo': 'إزالة',
  'logoHint': 'اختياري. يظهر في رأس التطبيق وعلى الورقة المطبوعة.',
  'logoPosition': 'موضع الشعار',
  'left': 'يسار',
  'center': 'وسط',
  'right': 'يمين',
  'seed': 'البذرة',
  'approvalRefused': 'الاعتماد يسجّل هذه البنود',
  'lockedMonth': 'مقفول: أعد الشهر إلى مسودة للتعديل',
  'prorateTarget': 'تقريب رقم الدكتور على أيام وجوده',
  'prorateTargetNote':
      'بيتحكم في الافتراضي الطالع من الإعدادات بس. الرقم المكتوب في الشهر '
          'بيتنفّذ زي ما هو، بدون أي تقريب.',
  'fairnessTolerance': 'تسامح العدالة (شيفتات الويكند والأعياد)',
  'fairnessWindow': 'نافذة العدالة (أي كود)',
  'paperSize': 'حجم الورق',
  'cannotGenerate': 'لا يمكن توليد الشهر بعد',
  'missingForGeneration': 'ناقص في القسم',
  'notFeasible': 'لن تُغطى كل الشيفتات في هذا الشهر',
  'generateAnyway': 'ولّد على أي حال',
  'hoursLimits': 'حدود الساعات',
  'hoursLimitsHint': 'أرقام قسمك. إن لم تحددها فلا يوجد فحص.',
  'maxHoursPerDay': 'أقصى ساعات في اليوم',
  'maxHoursPerWeek': 'أقصى ساعات في الأسبوع',
  'maxHoursPerMonth': 'أقصى ساعات في الشهر',
  'minHoursPerMonth': 'أدنى ساعات في الشهر',
  'holidays': 'الأعياد الرسمية',
  'holidaysHint': 'التواريخ التي يعتبرها قسمك عطلة. تُحتسب في العدّ مثل يوم نهاية الأسبوع.',
  'noHolidays': 'لا يوجد',
  'addHoliday': 'إضافة تاريخ',
  'whatIsShort': 'ما ينقص هذا الشهر',
  'loadExample': 'حمّل قسمًا تجريبيًا',
  'loadWard': 'حمّل مثال الجناح الصغير',
  'phone': 'الجوال',
  'phoneHint': 'يُطبع في بلوك بيانات الاتصال في الورقة',
  'leaveShortfall': 'نقص بسبب الإجازة',
  'reachable': 'المتاح',
  'worked': 'العمل الفعلي',
  'leaveDays': 'أيام إجازة',
  'leave': 'إجازة',
  'from': 'من',
  'to': 'إلى',
  'type': 'النوع',
  'annualLeave': 'إجازة سنوية',
  'leaveTypes': 'أنواع الإجازة',
  'leaveTypesHint': 'أسماء الإجازات في قسمك. تأخذ الإجازة أحدها، وتُطبع في الورقة.',
  'noLeaveTypes': 'لا يوجد',
  'addLeaveType': 'إضافة نوع',
  'leaveTypeNewHint': 'اكتب اسمًا أو اختر من الأعلى',
  'repairNumbers': 'إصلاح الأرقام',
  'repairTitle': 'إصلاح بتحريك الشيفتات',
  'repairBody': 'تُنقل الشيفتات بين الأطباء. لا يُعاد بناء يوم، ولا يُضاف شيفت أو يُحذف.',
  'repairNone': 'لا يمكن تحريك شيء: الأسباب في الأسفل.',
  'repairApply': 'تطبيق النقل',
  'repairDone': 'أُصلح الشهر.',
  'repairLocked': 'الشهر المعتمد مقفل. أعده مسودة أولًا.',
  'repairReason_rest': 'الراحة التي سيفقدها',
  'repairReason_blocks': 'حدود البلوكات',
  'repairReason_noFreeDay': 'كل يوم يمكن أخذه هو له أصلًا',
  'repairReason_numberHeld': 'كل شيفت يمكن نقله يحمله طبيب يحتاجه',
  'repairReason_surplus': 'الشهر يحمل شيفتات أكثر مما تدفعه الأرقام',
  'openReason_rest': 'الراحة التي ستُكسر',
  'openReason_blocks': 'حدود البلوكات',
  'openReason_noEligibleDay': 'لا طبيب متاح ذلك اليوم',
  'openReason_free': 'كان هناك طبيب متاح لأخذه',
  'arrangementsTried': 'ترتيبات جُرّبت',
  'overtimeLastResort': 'أوفر تايم، الشهر كان ناقصاً',
  'absencePaidFromSurplus': 'دُفع من الفائض',
  'overtimeWithoutShortfall': 'فوق عدده دون عجز',
  'why': 'السبب',
  'noHoursCode': 'بدون ساعات (إشراف): يشغل شيفتًا ولا تُحتسب له ساعات',
  'noApprover': 'لا يوجد مستخدم مسجّل الدخول',
  'headNameMissing': 'الاسم مطلوب: يُسجَّل الاعتماد باسمه.',
  'headIdentityNoConfig': 'لا يوجد قسم يُحفظ فيه الاسم، فلا يمكن تسجيله. افتح إعدادات القسم أولًا.',
  'approvalRecordedNothing': 'لم يُعتمد الشهر، ولم يُسجَّل شيء.',
  'chiefSignature': 'سطر التوقيع الأول',
  'directorSignature': 'سطر التوقيع الثاني',
  'directorName': 'الاسم فوق السطر الثاني',
  'directorNameHint': 'يُطبع فوق التوقيع الثاني، كما تُطبعه ورقتك',
  'signatureHint': 'يُطبع تحت الجدول، بكلمات قسمك',
  'chiefSign': 'رئيس قسم الطوارئ',
  'directorSign': 'مدير الشؤون الطبية',
  'headIdentityTitle': 'مَن يعتمد الشهر؟',
  'headIdentityBody': 'سطر الاعتماد على الورقة المطبوعة يحمل اسمك ودرجتك، ولا يُؤخذ من طبيب في القائمة.',
  'shiftKind': 'نوع الشيفت',
  'kind_clinical': 'سريري',
  'kind_supervision': 'إشرافي',
  'kind_administrative': 'إداري',
  'kind_educational': 'تعليمي',
  'inviteDoctor': 'أرسل لهذا الطبيب شهره',
  'inviteHint': 'يفتح الرابط فيرى شهره وحده، بلا حساب وبلا تسجيل. يستطيع طلب تبديل أو إجازة أو الاعتراض على شيفت، ويعيد إليك كودًا تلصقه في المراجعة.',
  'inviteNeedsMonth': 'ولّد الشهر أولًا، ثم يحمله الرابط.',
  'copyLink': 'انسخ الرابط',
  'requests': 'الطلبات',
  'pasteRequestCode': 'الصق كود الطبيب',
  'pasteCodeHint': 'الصق الكود الذي أرسله. لا يتغير شيء قبل أن تقبل.',
  'noRequests': 'لا توجد طلبات في الانتظار.',
  'awaitingYou': 'بانتظارك',
  'accepted': 'مقبول',
  'decidedAt': 'اتقرر {at}',
  'refused': 'مرفوض',
  'returnForAmendment': 'أعده للتعديل',
  'returnHint': 'يبقى مفتوحًا والخطوة التالية له. اكتب ما يعدّله.',
  'colleagueAgreed': 'وافق الطبيب الآخر',
  'colleagueAgreedAction': 'وافق الطبيب الآخر',
  'colleagueRefusedAction': 'رفض الطبيب الآخر',
  'colleagueHint': 'سجّل ما قاله الطبيب الآخر. الرئيس يقرر بعده.',
  'stateReturnedForAmendment': 'أُعيد للتعديل',
  'stateAwaitingColleague': 'عند الطبيب الآخر',
  'stateRefusedByColleague': 'رفضه الطبيب الآخر',
  'accept': 'قبول',
  'refuse': 'رفض',
  'yourAnswer': 'ردك عليه',
  'acceptLeaveHint': 'تُضاف الأيام إلى سجله كإجازة. أعد توليد الشهر لتطبيقها على الجدول.',
  'acceptOtherHint': 'يُسجَّل قبولك. الجدول نفسه لا يتغير: عدّل اليوم بنفسك عبر نفس الفحوص.',
  'refuseHint': 'لا يتغير شيء، ويبقى سببك مع الطلب.',
  'acceptedLeaveNote': 'أُضيفت الإجازة إلى سجله. أعد توليد الشهر لتطبيقها.',
  'leavePastStayWorked': 'من هذا النطاق مضت وتبقى كما هي',
  'leaveAllPast': 'كل أيام هذا النطاق مضت، فلم تُضف إجازة.',
  'leaveEndBeforeStart': 'لا يمكن أن يكون آخر يوم قبل أول يوم.',
  'leaveStartsToday': 'أُضيفت الإجازة من اليوم. الأيام التي مضت تبقى كما هي.',
  'acceptedOtherNote': 'تم القبول. عدّل اليوم بنفسك لتطبيقه.',
  'refusedNote': 'تم الرفض مع حفظ سببك.',
  'requestAdded': 'أُضيف الطلب إلى القائمة.',
  'badRequestCode': 'لم يُقرأ هذا الكود',
  'request_swap': 'تبديل',
  'request_objectionOnDay': 'اعتراض',
  'request_circumstance': 'ظرف',
  'request_leave': 'إجازة',
  'request_preference': 'تفضيل',
  'request_special': 'طلب',
  'swapTwoDays': 'اليوم الذي تتنازل عنه، واليوم الذي تريده',
  'dayHeGivesUp': 'اليوم الذي تتنازل عنه',
  'dayHeWants': 'اليوم الذي تريده',
  'pickDay': 'اختر يومًا',
  'givesUp': 'يتنازل عن',
  'wants': 'ويريد',
  'answerCode': 'أرسل إليه كود الرد',
  'answerCodeHint': 'يلصقه في شاشته فيرى ردك.',
  'answerFromHead': 'رد رئيس القسم',
  'pasteAnswer': 'الصق كود الرد',
  'answerAccepted': 'مقبول',
  'noAnswerYet': 'لا يوجد رد من رئيس القسم بعد.',
  'answerRefused': 'مرفوض',
  'doctorView': 'شهرك',
  'accountEmail': 'إيميل الحساب',
  'accountEmailHint': 'الإيميل اللي بيدخل بيه. فاضي معناه إنه لسه ملوش حساب.',
  'doctorNoRow': 'الحساب ده لسه مش مربوط بدكتور في القسم. اطلب من رئيس القسم يحط إيميلك على صفك.',
  'doctorNoMonth': 'حسابك مربوط بصفك، بس القسم لسه ما بناش شهر.',
  'doctorMonthNotApproved': 'أحدث شهر بناه القسم لسه مش معتمد، فمش بيتعرض هنا كجدول. اطلب من رئيس القسم يعتمده.',
  'openDoctorLink': 'افتح رابط طبيب',
  'doctorLinkHint': 'الصق الرابط أو الكود الذي أرسله لك رئيس القسم.',
  'open': 'فتح',
  'badDoctorLink': 'لم يُفتح هذا الرابط',
  'yourNumber': 'عددك',
  'yourDays': 'أيامك',
  'askHead': 'اطلب من رئيس القسم',
  'askSwap': 'اطلب تبديلًا',
  'askLeave': 'اطلب إجازة',
  'objectShift': 'اعترض على شيفت',
  'whichDay': 'أي يوم؟',
  'leaveRange': 'من أي يوم إلى أي يوم؟',
  'yourNote': 'أي تفصيل تحب تضيفه',
  'makeCode': 'أنشئ الكود',
  'yourCode': 'أرسل هذا الكود إلى رئيس القسم',
  'copy': 'نسخ',
  'copied': 'تم النسخ',
  'restDay': 'راحة',
  'nothingAssigned': 'لم يُسند إليك شيفت',
  'leaveNoteShort': 'شهرك أقل من عددك بسبب أيام الإجازة.',
  'saveDepartment': 'حفظ بيانات القسم',
  'departmentSaved': 'تم حفظ بيانات القسم',
  'headName': 'رئيس القسم',
  'headTitle': 'الدرجة',
  'tapShiftForNames': 'اضغط على شيفت لعرض الأسماء كاملة.',
  'departmentHint': 'الطوارئ',
  'hospitalHint': 'المستشفى التابع له القسم',
  'nameAndHospitalNeeded': 'تُطبع الورقة باسم المستشفى والقسم، فاكتبهما قبل الطباعة.',
  'needName': 'القسم بلا اسم بعد، والورقة تُطبع باسمه.',
  'needHospital': 'المستشفى لم يُحدَّد بعد، والورقة تُطبع باسمه.',
  'needNameAndHospital': 'لا القسم ولا مستشفاه محددان بعد، والورقة تُطبع بالاثنين.',
  'setDepartmentFirst': 'اكتب اسم القسم والمستشفى أولًا',
  'provisional': 'هذا الشهر بُني على هذا الجهاز. راجعه قبل النشر.',
  'builtByEngine': 'بُني بمحرك القسم',
  'moveUp': 'أعلى',
  'moveDown': 'أسفل',
  'provisionalTech': 'مؤقت: بُني دون اتصال بمحرك الاحتياط، لا بالمحرك الأساسي.',
  'sampleData': 'بيانات تجريبية - ليست قسمًا حقيقيًا',
  'fellBackToOffline': 'تعذّر الوصول إلى المحرك، فبُني هذا الشهر دون اتصال وهو مؤقت',
  'overrideReason': 'سبب الاعتماد رغم التحذير',
  'approveAnyway': 'اعتماد رغم التحذير',
  'overrideReasonRequired': 'السبب مطلوب.',
  'overridesCarried': 'استثناءات في هذا الشهر',
  'shortPosts': 'شيفتات بلا طبيب',
  'ruleBreaches': 'قواعد يخالفها الجدول',
  'whatNeedsAttention': 'ما يحتاج انتباهًا',
  'offNumberShort': 'خارج عددهم',
  'shortByLeaveShort': 'ناقص بسبب الإجازة',
  'openShort': 'بدون طبيب',
  'overTheRule': 'أكثر من القاعدة',
  'overTheRuleShort': 'أكثر من القاعدة',
  'oneMoreThanTheRule': 'واحد أكثر من القاعدة',
  'moreThanTheRule': 'أكثر من القاعدة',
  'rosterHolds': 'الشيفتات في الجدول',
  'rosterOverRule': 'الجدول فيه',
  'fromDay': 'من',
  'revision': 'المراجعة',
  'postWord': 'منصب',
  'leftDepartment': 'غادر القسم',
  'about': 'عن هذا الإصدار',
  'aboutLine': 'Resus-Rota. القواعد التي يطبّقها هذا الإصدار هي قواعد القسم، محمولة داخل التطبيق.',
  'appVersion': 'إصدار التطبيق',
  'rulesFileHash': 'بصمة ملف القواعد كما يُشحن',
  'rulesVersion': 'إصدار القواعد',
  'rulesHash': 'بصمة القواعد في هذا الإصدار',
  'rulesDeclaredHash': 'بصمة القواعد كما يعلنها المستند',
  'rulesHashMismatch': 'البصمتان لا تتطابقان. النص الذي يحمله هذا الإصدار يختلف عن البصمة المعلنة في المستند، وهذا يحتاج حسمًا قبل الاعتماد على الرقم.',
  'builtOn': 'تاريخ البناء',
  'bootToFirstFrame': 'أول رسم',
  'rulesVersionNote': 'يطبّق هذا الإصدار قواعد الإصدار {version} المحمولة داخل التطبيق.',
  'noLongerInDepartment': 'لم يعد في القسم',
  'approveAnywayNote': 'يُسجَّل الشهر بما هو مفتوح وبسبب المضي قدمًا، ويمكن إصلاحه بعد ذلك.',
  'notYetApproved': 'لم يعتمدها رئيس القسم بعد',
  'dayOff': 'راحة',
  'notBuiltForYou': 'لم يُبنَ هذا الشهر لك بعد.',
  'overTheDaysTheRuleAsks': 'أكثر مما تطلبه القاعدة في الأيام',
  'overrideWhat': 'ما تم تجاوزه',
  'blocksPublishing': 'يُسجَّل عند الاعتماد',
  'needsReview': 'يحتاج مراجعة',
  'nothingShort': 'لا يوجد نقص في هذا الشهر',
  'pageCountTitle': 'الطباعة',
  'onePage': 'ستُطبع على صفحة واحدة بحجم الورق المحدد.',
  'pagesBefore': 'ستُطبع على',
  'pages': 'صفحات بحجم الورق المحدد. لن يُصغَّر الخط لتدخل.',
  'month_1': 'يناير',
  'month_2': 'فبراير',
  'month_3': 'مارس',
  'month_4': 'أبريل',
  'month_5': 'مايو',
  'month_6': 'يونيو',
  'month_7': 'يوليو',
  'month_8': 'أغسطس',
  'month_9': 'سبتمبر',
  'month_10': 'أكتوبر',
  'month_11': 'نوفمبر',
  'month_12': 'ديسمبر',
  'weekday_1': 'الاثنين',
  'weekday_2': 'الثلاثاء',
  'weekday_3': 'الأربعاء',
  'weekday_4': 'الخميس',
  'weekday_5': 'الجمعة',
  'weekday_6': 'السبت',
  'weekday_7': 'الأحد',
  'notBalanced': 'التغطية والمطلوب غير متساويين',
  'rotaTab': 'الجدول',
  'checkTab': 'الفحص',
  'everyShift': 'كل شيفت محسوب',
  'checkClean': 'الشهر سليم',
  'checkShort': 'الشهر لا يسلم',
  'checkNothing': 'لا توجد قاعدة مُخالَفة في هذا الشهر.',
  'required': 'شيفتات الشهر',
  'version': 'الإصدار',
  'monthReady': 'معتمد وجاهز للتصدير',
  'guidedBlocked': 'أكمل المسار أولًا: الشهر يُبنى من قسمك، لا من قيمة افتراضية.',
  'guidedPath': 'المسار الموجَّه',
  'back': 'السابق',
  'next': 'التالي',
  'confirmStep': 'ثبّت الأرقام دي',
  'stepConfirmed': 'مؤكد',
  'confirmAllDefaults': 'ثبّت الافتراضيات كلها',
  'generateBlockedUnconfirmed': 'ثبّت خطوات القسم الأول، لأن رقم محدش ثبّته مش قرار.',
  'stepOf': 'الخطوة',
  'stepHospital': 'المستشفى وعطلة الأسبوع',
  'stepCodes': 'الأكواد وأوقاتها',
  'stepCover': 'التغطية لكل يوم',
  'stepLimits': 'الحدود',
  'stepDoctors': 'الأطباء والإجازات',
  'importRoster': 'استيراد جدول قديم',
  'importReferenceSheet': 'ورقة "{sheet}" ليست جدول شيفتات.',
  'importUnreadableSheet': 'تعذّرت قراءة ورقة "{sheet}" كجدول شيفتات. راجعها في Excel أو تخطّها.',
  'importSkipUnreadableSheet': 'تخطّي هذه الورقة',
  'importWorkbookTooLarge': 'اختر ملف Excel أصغر من 20 ميغابايت.',
  'importReviewWorkbook': 'راجع الأوراق قبل الحفظ. لن يتم اعتماد أي شهر.',
  'importSaveDrafts': 'حفظ الشهور كمسودات',
  'importSaving': 'جارٍ الحفظ…',
  'importSaveError': 'لم يكتمل الحفظ. راجع الشهور التي حُفظت قبل أن تحاول مرة أخرى.',
  'importPickPeriod': 'اختر أي يوم من الشهر الموجود في الورقة',
  'importMissingPeriod': 'اختر الشهر والسنة',
  'importLogo': 'الشعار من الملف',
  'importNoLogo': 'بدون شعار',
  'importNoRulesInFile': 'اضبط التغطية والقواعد في إعدادات القسم قبل بناء شهر جديد. الملف يوضح من عمل، لا قواعد القسم.',
  'importDepartmentChanged': 'تغيّر القسم. أغلق الشاشة وحاول مرة أخرى.',
  'importMonthAlreadySaved': '{department} عنده شهر {month} محفوظ بالفعل. الاستيراد مش هيستبدله.',
  'importMonthRepeated': 'شهر {month} متحدد في ورقتين. ألغِ تحديد واحدة.',
  'importBlanksAreOff': 'اعتبر الخانات الفارغة أيام راحة',
  'importMissingCode': 'حدّد معنى الرمز',
  'importMissingDoctor': 'طابق الاسم مع طبيب',
  'importNewShift': 'شيفت جديد',
  'importStarts': 'البداية (ساعة:دقيقة)',
  'importEnds': 'النهاية (ساعة:دقيقة)',
  'importP_dateOutsideImport': 'يوجد تاريخ في شهر مختلف أو لم يُقرأ',
  'importP_missingDays': 'توجد أيام غير موجودة في الورقة',
  'importP_duplicateDoctor': 'يوجد صفان لنفس الطبيب. طابق كل صف مع شخص مختلف.',
  'importPickFile': 'اختر ملف الإكسل',
  'importSheet': 'الورقة',
  'importHeaderTitle': 'الجدول يقول',
  'importCodesTitle': 'الرموز في الجدول',
  'importCodeKnown': 'رمز القسم نفسه',
  'importCodeFromLegend': 'دليل الجدول يوضحه',
  'importCodeUnknown': 'لا شيء في الجدول يوضحه',
  'importAsShift': 'شيفت',
  'importAsLeave': 'إجازة',
  'importAsDayOff': 'يوم راحة',
  'importAsIgnore': 'ليس من الجدول',
  'importAsUndecided': 'حدِّد',
  'importNamesTitle': 'الأسماء في الجدول',
  'importNotInDepartment': 'ليس من أطباء القسم',
  'importCoverTitle': 'التغطية في الجدول',
  'importRule': 'القاعدة',
  'importSheetNumber': 'الجدول يقول',
  'importCounted': 'المحسوب',
  'importOpen': 'افتح كشهر مسودة',
  'importSheetAmbiguous':
      '{count} أوراق في هذا الملف تسمّي هذا الشهر. اختر الورقة الصحيحة قبل فتح الشهر.',
  'importNeedDecisions': 'حدِّد كل رمز وكل اسم أولًا',
  'importFileError': 'تعذّر فتح الملف كجدول إكسل.',
  'importProblems': 'ما يمنع هذا الجدول',
  'importWarnings': 'انظر إلى هذا',
  'importLeaveFound': 'إجازات موجودة في الجدول',
  'importOpened': 'فُتح الشهر كمسودة من الجدول',
  'importShiftsWord': 'شيفتات',
  'importP_noTable': 'لا يوجد صف رؤوس أيام، فهذه الورقة ليست جدول شيفتات.',
  'importP_dayOutsideMonth': 'عمود يوم خارج هذا الشهر، وقد استُبعد.',
  'importP_noDayNumbers': 'لا أرقام أيام في الجدول، وأعمدته لا تطابق أيام الشهر.',
  'importP_dayRepeated': 'يوم واحد في عمودين.',
  'importP_noRows': 'وُجدت الرؤوس ولا صفوف أطباء تحتها.',
  'importP_headerHospital': 'ترويسة الجدول لا تذكر هذا المستشفى.',
  'importP_headerYear': 'الجدول يذكر سنة غير التي تُبنى.',
  'departmentSettings': 'إعدادات القسم',
  'departmentSettingsHint': 'الأكواد والتغطية والحدود والأطباء وأنواع الإجازات والتوقيعات',
  'rotaDoctorHeader': 'الطبيب',
  'rotaTotal': 'الإجمالي',
  'exportCoverLine': 'الغطاء {per} في اليوم · {filled} من {needed} شيفت أساسي مغطّى',
  'rotaCore': 'الأساسي',
  'rotaGrid': 'شبكة',
  'rotaWeek': 'الأسبوع',
  'rotaDay': 'يوم',
  'rotaDoctor': 'طبيب',
  'rotaCode': 'كود',
  'rotaNotApproved': '{month} لم يُعتمد بعد.',
  'rotaNotApprovedBody': 'يظهر الجدول هنا بعد اعتماد الشهر. اعتمده من شاشة الشهر، أو استخدم الأسهم بالأعلى لفتح شهر معتمد.',
  'rotaThisMonth': 'هذا الشهر',
  'rotaCoreRule': 'الغطاء {n} في اليوم',
  'rotaDaysShort': 'يوم ناقص عن الغطاء اللي حددته',
  'monthShort': 'الشهر ناقص {n} شيفت.',
  'monthShortSeveralAttempts': 'الشهر ده احتاج أكثر من محاولة',
  'monthShortBlocked': 'اللي منع الحل: {list}.',
  'blockerRest': 'الراحة',
  'blockerBlocks': 'البلوكات',
  'blockerNoDay': 'غياب يوم صالح',
  'blockerFree': 'دكتور كان فاضي والبوست فضل مفتوح',
  'monthCardExpand': 'اعرض أرقام الشهر',
  'monthCardCollapse': 'اقفل أرقام الشهر',
  'checkReportedOnly':
      'مُبلَّغ مش مرفوض: سقوف القاعدة 37 بتتقاس وتتقال، والشهر مايتقصّرش عشانها.',
  'refresh': 'تحديث',
  'refreshed': 'اتقرأ تاني من الجهاز.',
  'approveWhyClosed':
      'الشهر مقفول: اعتمده {by} بتاريخ {at}. مينفعش يتعتمد مرتين.',
  'amendLeave': 'تعديل الإجازة',
  'amendLeaveHint':
      'الإجازة معتمدة. التعديل بيحفظ المدى القديم ويسجّل التغيير كسجل لوحده بتاريخه وسببك.',
  'fromDate': 'من (سنة-شهر-يوم)',
  'toDate': 'إلى (سنة-شهر-يوم)',
  'amendReason': 'سبب التغيير',
  'amendSaved': 'الإجازة اتعدّلت والشهور اللي بتغطيها اتحدّثت.',
  'amendRefused': 'ماتحفظش: المدى أو السبب مرفوض.',
  'editAndResend': 'عدّل وابعت تاني',
  'resendHint': 'عدّل التواريخ، قول اللي اتغير، وابعتها تاني للرئيس.',
  'rotaCoreFilledLine':
      '{filled} شيفت أساسي متغطي · الغطاء محتاج {needed}',
  'rotaShortOn': 'ناقص {detail}',
  'rotaDoctorsUnder': 'أطباء أقل من رقمهم',
  'rotaDayShortOne': 'يوم ناقص عن الغطاء اللي حددته',
  'rotaDoctorUnderOne': 'دكتور أقل من رقمه',
  'rotaDoctorAtOne': 'دكتور عند رقمه بالضبط',
  'rotaDoctorsAt': 'أطباء عند رقمهم بالضبط',
  'rotaNoneOver': 'لا أحد فوق رقمه',
  'rotaEachAt': 'كل واحد يقرأ رقمه في عمود الإجمالي',
  'rotaPullUp': 'اسحب لأعلى للسعة',
  'rotaWeekFilled': 'شيفت أساسي متغطي',
  'rotaWeekFilledOf': 'من {needed} يحتاجها الأساسي',
  'rotaWeekShort': 'يوم ناقص كود أساسي',
  'rotaWeekShortOf': 'من {days} في هذا الأسبوع',
  'rotaNobody': 'لا أحد على هذا الشيفت',
  'rotaNoHours': 'بلا ساعات',
  'rotaOff': 'راحة',
  'rotaShiftsWorked': 'شيفتات عملها',
  'rotaNights': 'ليالٍ',
  'rotaDaysOff': 'أيام راحة',
  'rotaSupervision': '{n} إشراف',
  'rotaOfShifts': '{worked} من {number} شيفت',
  'rotaShortOfNumber': 'ناقص {n} عن رقمه',
  'rotaOverNumber': 'زائد {n} عن رقمه',
  'rotaAtNumber': 'عند رقمه',
  'firstRunQuestion': 'تحب تبدأ إزاي؟',
  'firstRunBackupTitle': 'عندي نسخة احتياطية',
  'firstRunBackupBody': 'استعيد الأقسام والشهور من الملف.',
  'firstRunImportTitle': 'عندي ملف جدول قديم',
  'firstRunImportBody': 'استورد جدول موجود.',
  'firstRunFreshTitle': 'أبدأ من الأول',
  'firstRunFreshBody': 'اضبط إعدادات أول قسم.',
  'backupRestoreTitle': 'النسخ الاحتياطي والاستعادة',
  'backupDownloadStarted': 'بدأ تنزيل الملف: {name}',
  'backupSavedAs': 'اتحفظت النسخة: {name}',
  'backupSaveFailed': 'مقدرناش نحفظ النسخة الاحتياطية. مفيش بيانات اتغيّرت.',
  'backupNotValid':
      'الملف مش نسخة كاملة صالحة من Resus-Rota. مفيش بيانات اتغيّرت.',
  'backupOpenFailed': 'مقدرناش نفتح الملف. مفيش بيانات اتغيّرت.',
  'backupReplaceTitle': 'تستبدل البيانات على الجهاز ده؟',
  'backupReplaceBody':
      'النسخة اللي اخترتها هتستبدل كل الأقسام والشهور والطلبات والإعدادات الحالية. أي حاجة مش في الملف هتتمسح.',
  'backupReplaceAction': 'استبدال واستعادة',
  'backupRestored': 'تمت استعادة النسخة.',
  'backupStale': 'البيانات اتغيّرت. اختار الملف تاني عشان تراجع التغييرات.',
  'backupRollbackFailed':
      'الاستعادة مرجعتش كل البيانات المحفوظة. سيب التطبيق مفتوح ونزّل نسخة من البيانات اللي لسه ظاهرة قبل ما تقفله.',
  'backupRestoreFailed': 'الاستعادة ما تمتّش. بياناتك الحالية ما اتغيّرتش.',
  'backupIntro':
      'احفظ كل الأقسام والشهور والإعدادات في ملف واحد. فيه بيانات فريق العمل، فاحتفظ بيه في مكان خاص.',
  'backupSaveAction': 'حفظ نسخة احتياطية',
  'backupChooseAction': 'اختيار ملف نسخة احتياطية',
  'backupReviewAction': 'مراجعة الاستبدال',
  'backupFrom': 'نسخة احتياطية بتاريخ {date}',
  'backupInThisFile': 'محتوى الملف',
  'backupNoMonths': 'مفيش شهور محفوظة',
  'backupOnDeviceNow': 'الموجود على الجهاز دلوقتي (هيتستبدل)',
  'backupWillReplace': 'البيانات والإعدادات الحالية هتتستبدل، مش هتتدمج.',
  'backupDiscardsDraft': 'المسودة المفتوحة غير المحفوظة هتتمسح كمان.',
  'backupCounts':
      'الأقسام: {departments} · الشهور: {months}\nالطلبات: {requests} · إصدارات الإعدادات: {settings}',
  'listSeparator': '، ',
  'languageEnglish': 'English',
  'languageArabic': 'العربية',
  'leftOn': 'غادر {date}',
  'nightWord': 'ليلي',
  'accountsTitle': 'الحسابات',
  'accountsDemo': 'الحسابات (قسم تجريبي)',
  'accountsDemoHint': 'دخول على قسم مخترع. مش بيلمس شهورك.',
  'accountsDemoBanner': 'قسم تجريبي على قسم مخترع. مفيش حاجة هنا بتقرا أو بتغيّر شهر.',
  'accountsNoAddress': 'مفيش عنوان للحسابات في البيلد ده. ابني بـ --dart-define=ACCOUNTS_URL=https://... عشان توصل للخدمة.',
  'accountsEmail': 'الإيميل',
  'accountsPassword': 'كلمة السر',
  'accountsSignIn': 'دخول',
  'accountsSignOut': 'خروج',
  'accountsCreateHead': 'أنشئ القسم ورئيسه',
  'accountsCreateHeadHint': 'أول حساب في القسم هو رئيسه. الإيميل وكلمة السر اللي فوق هما اللي هيتستخدموا.',
  'accountsDepartmentName': 'اسم القسم',
  'accountsSignedIn': 'مسجّل الدخول',
  'accountsDepartmentValue': 'القسم: {name}',
  'accountsRoleValue': 'الدور: {role}',
  'accountsRoleHead': 'رئيس القسم',
  'accountsRoleDoctor': 'طبيب',
  'accountsSessionEnds': 'الجلسة بتنتهي {when}',
  'accountsInviteTitle': 'اعزم طبيب',
  'accountsDoctorId': 'معرّف الطبيب (اختياري)',
  'accountsInvite': 'اعمل لينك دعوة',
  'accountsInviteLink': 'لينك الدعوة',
  'accountsInviteOnce': 'اللينك بيظهر مرة واحدة. الخدمة بتحتفظ بهاشه بس.',
  'accountsInviteNotYet': 'الطبيب بيفتحه عشان يحط كلمة سر، لحد {when}. الصفحة دي هي الخطوة الجاية ولسه مش في البيلد ده.',
  'accountsBusy': 'شغال...',
  'accountsWrong': 'الإيميل أو كلمة السر غلط',
  'accountsExpired': 'الجلسة خلصت. ادخل تاني.',
};

/// v848 (main, 22 Dec): ONE CLAUSE NAMING WHY A DOCTOR IS SHORT. The validator
/// counts the days each constraint accounts for and passes the winner in `why`;
/// this turns it into the sentence the doctor reads. English and Arabic are kept
/// side by side on purpose - the same three reasons, the same order.
String shortWhyEn(Map<String, String> args) {
  switch (args['why'] ?? '') {
    case 'leave':
      return 'on leave ${args['dates'] ?? ''}';
    case 'codes':
      return 'he may work ${args['codes'] ?? ''}, and this cover needs others';
    case 'engine':
      return 'the engine could not place ${args['n'] ?? ''} of the posts it tried';
    default:
      return '';
  }
}

String shortWhyAr(Map<String, String> args) {
  switch (args['why'] ?? '') {
    case 'leave':
      return 'في إجازة ${args['dates'] ?? ''}';
    case 'codes':
      return 'المسموح له ${args['codes'] ?? ''}، وهذه التغطية تحتاج غيرها';
    case 'engine':
      return 'لم يتمكن المحرك من توزيع ${args['n'] ?? ''} من الشيفتات '
          'التي حاول توزيعها';
    default:
      return '';
  }
}


/// Where a sentence a reader sees is allowed to live outside the key maps.
///
/// The plan of 22 December 2026 is explicit: a sentence a doctor reads lives in
/// the key maps, not inline in the code, because inline prose with its own
/// Arabic branch is translated and invisible at the same time - the key audit
/// only sees keys a screen calls. One exception is allowed: a string used once,
/// in one language pair, may stay inline if it is registered in a list the audit
/// reads. This is that list.
///
/// Each entry is a file under `lib/` that carries a word in Arabic, or a
/// bilingual pair, outside `l10n.dart`, with the reason it is not a key. The
/// audit in test/item50_language_rule_test.dart fails on a file with Arabic in it
/// that is not here, and on an entry here for a file that no longer has one: the
/// list cannot rot in either direction.
const List<String> inlineProse = [
  // The four theme names, each with its Arabic beside it in one place. They are
  // shown in Settings through Palette.name, which picks the language.
  'src/theme/theme.dart',
  // The honorifics a name may begin with, in both scripts. They are read, not
  // written: the parser strips a title off a name.
  'src/ui/widgets.dart',
  // The rules document's titles in Arabic. The document's titles are English and
  // a heading is the first thing read on the Check tab, so an Arabic screen that
  // printed one was showing a sentence the doctor cannot read (his report,
  // 27 December 2026). One place, beside their rule numbers.
  'src/ui/rule_titles.dart',
  // The Arabic list separator, the one punctuation mark that differs. It is
  // written where a list is joined, not read from a sentence.
  'src/ui/today.dart',
  'src/ui/setup.dart',
  // The head's own words, quoted beside the rule they decided ("the head
  // edits by hand and takes a warning"). A record of a decision, kept where
  // the decision is enforced; nothing here is a sentence the app shows.
  'src/store/store.dart',
  // Rule 36's decision of 26 December, quoted in the balance pass so the
  // reading of the rule travels with the code that applies it. A record of a
  // decision, not a sentence the app shows.
  'src/engine/generator.dart',
  // The import vocabularies: the words a department's own workbook uses for a
  // month, a leave, a name column or a notes sheet. They are matched, never
  // shown, and they belong to the reader's file rather than to the app.
  'src/import/sheet_month.dart',
  'src/import/code_mapper.dart',
  'src/import/grid_finder.dart',
  'src/import/workbook_import.dart',
  'src/ui/import_month.dart',
  // The validator's own names for two rules, carried from the rules document in
  // the language the document states them in.
  'src/validation/validator.dart',
  // Comments that quote the owner's own words, kept in his language because the
  // wording is his.
  'src/model/model.dart',
  'src/engine/fairness_stages.dart',
  'src/engine/engine_route.dart',
  'src/ui/shell.dart',
  'src/ui/month.dart',
  'src/ui/month_table.dart',
];
