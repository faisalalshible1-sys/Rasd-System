// =====================================================================
// تفعيل الحساب بالجهة والصفة (الترحيل 59): يختار المدير الجهة من الهيكل كاملاً
// (الأقسام ووحداتها، والمكاتب ووحداتها) ثم الصفة، فتُترجم إلى الدور والقسم والوحدة.
// الحساب والعرض فقط؛ التحقق في set_user_placement بقاعدة البيانات.
// =====================================================================

import 'models.dart';
import 'units.dart';

/// الصفة: رئيس (قسم أو وحدة)، مدير مكتب، موظف. تُحفظ في profiles.title للعرض ولا تغيّر صلاحية.
const titleHead = 'head';
const titleManager = 'manager';
const titleStaff = 'staff';

/// جهة في الهيكل: مفتاحها ('dept:supervision'، 'unit:planning'، 'office:contracts'، 'special:security')
/// واسمها كما يظهر في القائمة، والصفات المتاحة فيها بالترتيب (المفتاح، التسمية).
class OrgEntity {
  const OrgEntity(this.key, this.name, this.titles);

  final String key;
  final String name;
  final List<(String, String)> titles;

  String get kind => key.split(':').first;
  String get ref => key.substring(key.indexOf(':') + 1);
}

/// ما تُترجم إليه الجهة والصفة.
class Placement {
  const Placement(this.role, {this.department, this.unit, this.unitHead = false, this.title});

  final AppRole role;
  final String? department;
  final String? unit;
  final bool unitHead;
  final String? title;
}

const _headStaff = [(titleHead, 'رئيس'), (titleStaff, 'موظف')];
const _managerStaff = [(titleManager, 'مدير المكتب'), (titleStaff, 'موظف')];

/// المكاتب بأسمائها.
const officeNames = {
  'director': 'مكتب مدير المكتب',
  'contracts': 'مكتب العقود والتوريدات والمستخلصات',
  'planning': 'مكتب التخطيط وضمان الجودة',
  'audit': 'مكتب المراجعة الداخلية',
};

/// اسم مختصر للمكتب في الصفة («مدير مكتب العقود»).
const _officeShort = {
  'director': 'مكتب المدير',
  'contracts': 'مكتب العقود',
  'planning': 'مكتب التخطيط وضمان الجودة',
  'audit': 'مكتب المراجعة الداخلية',
};

/// الوحدات التي هي مكتب قائم بذاته: صفة رئيسها «مدير المكتب».
const _officeUnits = {'safety'};

/// أين تقع الوحدة (للاسم في القائمة).
String _unitParent(String unit) => switch (unitSectionOf[unit]) {
      'heritage' => 'قسم الترميم',
      'acceptance' => 'المطابقة والاستلام',
      'planning_qa' => 'مكتب التخطيط',
      'cycle' || 'procurement' => 'مكتب العقود',
      _ => '',
    };

/// الهيكل كاملاً بالترتيب: الأقسام ثم وحداتها، فالمكاتب ثم وحداتها، فالأمن السيبراني والخدمة الذاتية.
/// [departments]: (المفتاح، الاسم) من جدول الأقسام.
List<OrgEntity> orgEntities(List<(String, String)> departments) {
  final deptUnits = [for (final u in unitKeys) if (unitSectionOf[u] == 'heritage' || unitSectionOf[u] == 'acceptance') u];
  return [
    for (final (k, n) in departments) OrgEntity('dept:$k', 'قسم $n', _headStaff),
    for (final u in deptUnits) OrgEntity('unit:$u', '${unitNames[u]} (${_unitParent(u)})', _headStaff),
    const OrgEntity('office:director', 'مكتب مدير المكتب', [(titleStaff, 'موظف')]),
    const OrgEntity('office:contracts', 'مكتب العقود والتوريدات والمستخلصات', _managerStaff),
    OrgEntity('unit:extracts', '${unitNames['extracts']} (مكتب العقود)', _headStaff),
    OrgEntity('unit:contracts_procurement', '${unitNames['contracts_procurement']} (مكتب العقود)', _headStaff),
    const OrgEntity('office:planning', 'مكتب التخطيط وضمان الجودة', _managerStaff),
    for (final u in unitsOfSection('planning_qa')) OrgEntity('unit:$u', '${unitNames[u]} (مكتب التخطيط)', _headStaff),
    OrgEntity('unit:safety', unitNames['safety']!, _managerStaff),
    const OrgEntity('office:audit', 'مكتب المراجعة الداخلية', _managerStaff),
    const OrgEntity('special:security', 'الأمن السيبراني', [(titleHead, 'مسؤول الأمن السيبراني (CISO)')]),
    const OrgEntity('special:self', 'موظف خدمة ذاتية (ما صُرف لي)', [(titleStaff, 'موظف')]),
  ];
}

/// ترجمة الجهة والصفة إلى الدور والقسم والوحدة.
Placement? placementFor(String entity, String title) {
  final i = entity.indexOf(':');
  if (i < 0) return null;
  final kind = entity.substring(0, i);
  final ref = entity.substring(i + 1);
  final head = title == titleHead || title == titleManager;
  switch (kind) {
    case 'dept':
      if (ref == 'logistics' && head) return const Placement(AppRole.logisticsHead, department: 'logistics', title: titleHead);
      return Placement(head ? AppRole.deptHead : AppRole.deptStaff, department: ref, title: head ? titleHead : titleStaff);
    case 'unit':
      final sec = unitSectionOf[ref];
      if (sec == null) return null;
      // وحدتا مكتب العقود: دور «مكتب العقود» مع الوحدة ورئاستها (الترحيل 58)
      if (sec == 'cycle' || sec == 'procurement') {
        return Placement(AppRole.contracts, unit: ref, unitHead: head, title: head ? titleHead : titleStaff);
      }
      final t = head ? (_officeUnits.contains(ref) ? titleManager : titleHead) : titleStaff;
      return head ? Placement(AppRole.unitHead, unit: ref, unitHead: true, title: t) : Placement(AppRole.deptStaff, unit: ref, title: t);
    case 'office':
      final role = switch (ref) {
        'director' => AppRole.officeStaff,
        'contracts' => AppRole.contracts,
        'planning' => AppRole.planningQa,
        'audit' => AppRole.internalAudit,
        _ => null,
      };
      if (role == null) return null;
      return Placement(role, title: ref == 'director' ? titleStaff : (head ? titleManager : titleStaff));
    case 'special':
      return switch (ref) {
        'security' => const Placement(AppRole.securityAuditor, title: titleHead),
        'self' => const Placement(AppRole.employee, title: titleStaff),
        _ => null,
      };
  }
  return null;
}

/// الجهة والصفة من حساب قائم (لملء النافذة). null إن لم يُسند بعد.
(String, String)? entityOf(Profile p, String? title) {
  final r = p.role;
  final u = p.unit;
  String t(String fallback) => (title == null || title.isEmpty) ? fallback : title;
  switch (r) {
    case null:
    case AppRole.director:
      return null;
    case AppRole.securityAuditor:
      return ('special:security', titleHead);
    case AppRole.employee:
      return ('special:self', titleStaff);
    case AppRole.officeStaff:
      return ('office:director', titleStaff);
    case AppRole.contracts:
      if (u == 'extracts' || u == 'contracts_procurement') return ('unit:$u', p.unitHead ? titleHead : titleStaff);
      return ('office:contracts', t(titleStaff) == titleManager ? titleManager : titleStaff);
    case AppRole.planningQa:
      return ('office:planning', t(titleManager) == titleStaff ? titleStaff : titleManager);
    case AppRole.internalAudit:
      return ('office:audit', t(titleManager) == titleStaff ? titleStaff : titleManager);
    case AppRole.logisticsHead:
      return ('dept:logistics', titleHead);
    case AppRole.deptHead:
      return ('dept:${p.department ?? 'supervision'}', titleHead);
    case AppRole.deptStaff:
      if (u != null) return ('unit:$u', titleStaff);
      return ('dept:${p.department ?? 'supervision'}', titleStaff);
    case AppRole.unitHead:
      if (u == null) return null;
      return ('unit:$u', _officeUnits.contains(u) ? titleManager : titleHead);
  }
}

/// الصفة كما تظهر بجانب الاسم: «رئيس قسم الإشراف والتنسيق»، «موظف وحدة الآثار»، «مدير مكتب العقود».
/// [departmentName]: اسم القسم من جدوله.
String positionLabel(Profile p, String? title, String Function(String?) departmentName) {
  final e = entityOf(p, title);
  if (e == null) return p.role?.label ?? 'بانتظار التفعيل';
  final (entity, t) = e;
  final ref = entity.substring(entity.indexOf(':') + 1);
  final head = t == titleHead || t == titleManager;
  final base = switch (entity.split(':').first) {
    'dept' => ref == 'logistics' && head ? 'رئيس قسم ${departmentName(ref)}' : '${head ? 'رئيس' : 'موظف'} قسم ${departmentName(ref)}',
    'unit' => _officeUnits.contains(ref)
        ? '${head ? 'مدير' : 'موظف'} ${unitNames[ref]}'
        : '${head ? 'رئيس' : 'موظف'} ${unitNames[ref] ?? ref}',
    'office' => ref == 'director' ? 'موظف مكتب المدير' : '${t == titleManager ? 'مدير' : 'موظف'} ${_officeShort[ref] ?? ref}',
    _ => ref == 'security' ? AppRole.securityAuditor.label : AppRole.employee.label,
  };
  // حساب قديم بوحدة لا تتبع جهته: تُذكر وحدته
  if (p.unit != null && !entity.startsWith('unit:')) return '$base · ${p.unitHead ? 'رئيس ' : ''}${unitNames[p.unit] ?? p.unit}';
  return base;
}
