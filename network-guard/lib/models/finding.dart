/// How worried the user should be about something.
enum Severity {
  ok,
  info,
  warning,
  danger;

  bool operator >=(Severity other) => index >= other.index;

  static Severity max(Iterable<Severity> all) =>
      all.fold(Severity.ok, (a, b) => b.index > a.index ? b : a);
}

enum FindingCategory {
  network('Network'),
  devices('Devices'),
  router('Router'),
  upnp('Port forwarding'),
  dns('DNS'),
  https('HTTPS');

  const FindingCategory(this.label);
  final String label;
}

/// One item on the results screen: something we checked and what it means.
class Finding {
  const Finding({
    required this.id,
    required this.severity,
    required this.category,
    required this.title,
    required this.detail,
    this.advice,
  });

  /// Stable identifier, e.g. `router-port-23`.
  final String id;
  final Severity severity;
  final FindingCategory category;
  final String title;
  final String detail;

  /// What the user should do about it, if anything.
  final String? advice;

  @override
  String toString() => '[${severity.name}] $title';
}

enum CheckStatus {
  pass,
  info,
  warn,
  fail,
  skipped;

  Severity get severity => switch (this) {
        CheckStatus.pass => Severity.ok,
        CheckStatus.info || CheckStatus.skipped => Severity.info,
        CheckStatus.warn => Severity.warning,
        CheckStatus.fail => Severity.danger,
      };
}

/// The outcome of one DNS or HTTPS test.
class CheckResult {
  const CheckResult({
    required this.id,
    required this.title,
    required this.status,
    required this.detail,
    this.advice,
  });

  final String id;
  final String title;
  final CheckStatus status;
  final String detail;
  final String? advice;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'status': status.name,
        'detail': detail,
        if (advice != null) 'advice': advice,
      };

  factory CheckResult.fromJson(Map<String, dynamic> j) => CheckResult(
        id: j['id'] as String,
        title: j['title'] as String,
        status: CheckStatus.values.byName(j['status'] as String),
        detail: j['detail'] as String,
        advice: j['advice'] as String?,
      );
}
