import 'package:flutter_test/flutter_test.dart';
import 'package:dc_app/models.dart';
import 'package:dc_app/org_positions.dart';

void main() {
  const depts = [('supervision', 'الإشراف والتنسيق'), ('technical', 'الشؤون الفنية'), ('restoration', 'الترميم'),
    ('acceptance', 'المطابقة والاستلام'), ('logistics', 'الخدمات اللوجستية')];
  String dn(String? k) => depts.firstWhere((d) => d.$1 == k, orElse: () => ('', k ?? '')).$2;

  test('كل جهة وصفة تُترجم إلى إسناد يعود إليها (الترحيل 59)', () {
    for (final e in orgEntities(depts)) {
      for (final (t, _) in e.titles) {
        final p = placementFor(e.key, t)!;
        final profile = Profile(
          id: 'x',
          fullName: 'س',
          email: 'a@b.c',
          role: p.role,
          department: p.department,
          active: true,
          unit: p.unit,
          unitHead: p.unitHead,
        );
        expect(entityOf(profile, p.title), (e.key, t), reason: '${e.key} / $t');
      }
    }
  });

  test('الترجمة إلى الأدوار', () {
    expect(placementFor('dept:logistics', titleHead)!.role, AppRole.logisticsHead);
    expect(placementFor('dept:supervision', titleStaff)!.role, AppRole.deptStaff);
    expect(placementFor('unit:planning', titleStaff)!.unit, 'planning');
    expect(placementFor('unit:planning', titleStaff)!.role, AppRole.deptStaff);
    expect(placementFor('unit:safety', titleManager)!.role, AppRole.unitHead);
    expect(placementFor('unit:contracts_procurement', titleHead)!.role, AppRole.contracts);
    expect(placementFor('unit:contracts_procurement', titleHead)!.unitHead, isTrue);
    expect(placementFor('office:audit', titleStaff)!.role, AppRole.internalAudit);
  });

  test('الصفة كما تظهر', () {
    Profile pr(AppRole r, {String? d, String? u, bool h = false}) =>
        Profile(id: 'x', fullName: 'س', email: 'a@b.c', role: r, department: d, active: true, unit: u, unitHead: h);
    expect(positionLabel(pr(AppRole.deptHead, d: 'supervision'), 'head', dn), 'رئيس قسم الإشراف والتنسيق');
    expect(positionLabel(pr(AppRole.deptStaff, u: 'antiquities', d: 'restoration'), 'staff', dn), 'موظف وحدة الآثار');
    expect(positionLabel(pr(AppRole.contracts), 'manager', dn), 'مدير مكتب العقود');
    expect(positionLabel(pr(AppRole.unitHead, u: 'safety', h: true), 'manager', dn), 'مدير مكتب السلامة المهنية');
    expect(positionLabel(pr(AppRole.logisticsHead, d: 'logistics'), 'head', dn), 'رئيس قسم الخدمات اللوجستية');
  });
}
