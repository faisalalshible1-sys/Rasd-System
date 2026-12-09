import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../models.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../../services/export.dart';
import '../../org_positions.dart';
import '../../units.dart';
import 'control_panel.dart';
import 'user_details.dart';

/// المستخدمون والأدوار: البيانات الكاملة، والتفعيل والإيقاف والدور والقسم والبريد، والحذف.
class UsersSection extends StatefulWidget {
  const UsersSection({super.key});

  @override
  State<UsersSection> createState() => _UsersSectionState();
}

class _UsersSectionState extends State<UsersSection> {
  String _filter = 'all';
  String _q = '';

  bool _exporting = false;

  static String roleTextOf(AppState app, Profile u) {
    if (u.role == AppRole.director) return 'مدير المكتب · المسؤول الأول والأخير';
    if (u.role == null) return 'بانتظار التفعيل';
    final r = app.positionOf(u);
    return u.active ? r : '$r · موقوف';
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final sem = Sem.of(context);
    final q = normalizeArabic(_q);
    final all = app.people.values.toList();
    final users = all.where((u) {
      final ok = switch (_filter) {
        'pending' => !u.active && u.role == null,
        'active' => u.active,
        'disabled' => !u.active && u.role != null,
        _ => true,
      };
      if (!ok) return false;
      if (q.isNotEmpty && !normalizeArabic('${u.displayName} ${u.email} ${roleTextOf(app, u)}').contains(q)) return false;
      return true;
    }).toList()
      ..sort((a, b) {
        int rank(Profile p) => p.role == AppRole.director ? 0 : (!p.active && p.role == null ? 1 : (p.active ? 2 : 3));
        final r = rank(a).compareTo(rank(b));
        return r != 0 ? r : a.displayName.compareTo(b.displayName);
      });
    int count(String f) => all.where((u) => switch (f) {
          'pending' => !u.active && u.role == null,
          'active' => u.active,
          'disabled' => !u.active && u.role != null,
          _ => true,
        }).length;

    return PageBody(
      onRefresh: app.loadAll,
      children: [
        PageHeader(
          icon: Icons.group_outlined,
          title: 'المستخدمون والأدوار',
          subtitle: app.isDirector
              ? 'اضغط أي مستخدم لعرض بياناته كاملة وتعديل صلاحياته أو حذفه. ينشئ الموظف حسابه من شاشة الدخول فيظهر هنا «بانتظار التفعيل». دور مدير المكتب لا يُمنح من التطبيق.'
              : 'اضغط أي مستخدم لعرض بياناته كاملة: الحساب والأمان والأجهزة وسجل الدخول والنشاط. للاطلاع فقط.',
          actions: [
            OutlinedButton.icon(
              onPressed: _exporting ? null : () => _export(app),
              icon: _exporting
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.download_rounded),
              label: const Text('تصدير Excel'),
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final f in const [('all', 'الكل'), ('pending', 'بانتظار التفعيل'), ('active', 'مفعّلون'), ('disabled', 'موقوفون')])
              ChoiceChip(
                label: Text('${f.$2} (${count(f.$1)})'),
                selected: _filter == f.$1,
                showCheckmark: false,
                onSelected: (_) => setState(() => _filter = f.$1),
              ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          decoration: fieldDeco('بحث بالاسم أو البريد أو الدور', prefixIcon: const Icon(Icons.search)),
          onChanged: (v) => setState(() => _q = v),
        ),
        const SizedBox(height: 14),
        if (users.isEmpty) const EmptyState(icon: Icons.person_search_outlined, title: 'لا يوجد مستخدمون بهذا التصنيف'),
        for (final u in users)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: sem.surface,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: sem.rule)),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => openUserDetails(context, u.id),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      InitialsAvatar(
                        name: u.displayName,
                        color: u.role == AppRole.director
                            ? Theme.of(context).colorScheme.primary
                            : (u.active ? sem.ok : (u.role == null ? sem.wip : sem.muted)),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(u.displayName, style: const TextStyle(fontWeight: FontWeight.w700)),
                            Text(u.email, textDirection: TextDirection.ltr, style: TextStyle(color: sem.muted, fontSize: 12.5)),
                            const SizedBox(height: 4),
                            ToneBadge(roleTextOf(app, u),
                                color: u.role == AppRole.director
                                    ? Theme.of(context).colorScheme.primary
                                    : (u.active ? sem.ok : (u.role == null ? sem.wip : sem.danger))),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_left_rounded, color: sem.muted),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _export(AppState app) async {
    setState(() => _exporting = true);
    try {
      final rows = app.v2Ready ? await app.securityUsers() : const <Map<String, dynamic>>[];
      final path = await exportUsersXlsx(app, rows);
      if (mounted && path != null) showToast(context, 'حُفظ الملف: $path');
    } catch (e) {
      if (mounted) showToast(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }
}

/// نافذة تعديل صلاحيات مستخدم (لمدير المكتب).
Future<void> openUserEditor(BuildContext context, AppState app, Profile u) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
      child: _UserEditor(app: app, user: u),
    ),
  );
}

class _UserEditor extends StatefulWidget {
  const _UserEditor({required this.app, required this.user});

  final AppState app;
  final Profile user;

  @override
  State<_UserEditor> createState() => _UserEditorState();
}

class _UserEditorState extends State<_UserEditor> {
  /// الجهة والصفة (الترحيل 59)، مثل ('unit:planning', 'staff').
  late String _entity;
  late String _title;
  late bool _active;
  late final TextEditingController _name;
  late final TextEditingController _email;

  /// وحدة حساب قديم لا تتبع جهته (مثل موظف مكتب المدير المُسنَد إلى وحدة): تبقى ما لم تتغير الجهة.
  String? _legacyUnit;
  bool _legacyHead = false;
  (String, String)? _initial;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final u = widget.user;
    _initial = entityOf(u, widget.app.userTitles[u.id]);
    _entity = _initial?.$1 ?? '';
    _title = _initial?.$2 ?? '';
    final p = _initial == null ? null : placementFor(_initial!.$1, _initial!.$2);
    if (p != null && u.unit != null && p.unit != u.unit) {
      _legacyUnit = u.unit;
      _legacyHead = u.unitHead;
    }
    _active = u.active || u.role == null;
    _name = TextEditingController(text: u.fullName);
    _email = TextEditingController(text: u.email);
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    super.dispose();
  }

  List<OrgEntity> get _entities => orgEntities([for (final d in widget.app.departments) (d.key, d.name)]);

  OrgEntity? get _current {
    for (final e in _entities) {
      if (e.key == _entity) return e;
    }
    return null;
  }

  Placement? get _placement => _entity.isEmpty || _title.isEmpty ? null : placementFor(_entity, _title);

  Future<void> _save() async {
    var p = _placement;
    if (_active && p == null) {
      setState(() => _error = 'اختر الجهة والصفة قبل التفعيل.');
      return;
    }
    // الجهة والصفة لم تتغيرا: تبقى وحدة الحساب القديم كما هي
    if (p != null && _legacyUnit != null && _initial == (_entity, _title)) {
      p = Placement(p.role, department: p.department, unit: _legacyUnit, unitHead: _legacyHead, title: p.title);
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final newEmail = _email.text.trim().toLowerCase();
      if (newEmail.isNotEmpty && newEmail != widget.user.email.toLowerCase()) {
        await widget.app.setUserEmail(widget.user.id, newEmail);
      }
      await widget.app.setUserPlacement(widget.user.id, p, active: _active, fullName: _name.text.trim());
      if (!_active && widget.user.active && widget.app.v2Ready) {
        try {
          await widget.app.revokeUserSessions(widget.user.id);
        } catch (_) {}
      }
      if (!mounted) return;
      showToast(context, _active ? 'حُفظت صلاحيات ${_name.text.trim()}' : 'أُوقف الحساب وأُخرج من أجهزته');
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = friendlyError(e);
        });
      }
    }
  }

  /// ما تعنيه الصفة المختارة من صلاحيات.
  String? _hint(Placement p) => switch (p.role) {
        AppRole.securityAuditor => 'يُطلب منه تفعيل التحقق بخطوتين عند دخوله، ولا يرى شيئاً قبل ذلك.',
        AppRole.deptStaff => 'يطّلع على صفحات جهته${p.unit == null ? '' : ' ويكتب في سجلات وحدته'}. اختر ما يعدّله غير ذلك من «الصلاحيات الدقيقة» في صفحة المستخدم بعد الحفظ.',
        AppRole.unitHead => 'يكتب في سجلات وحدته ويحذفها، ويطّلع على وحدات جهته وصفحاتها.',
        AppRole.internalAudit => 'اطلاع فقط على كل ما هو مالي، ولا تُمنح له صلاحيات دقيقة. تُسحب منه أي صلاحيات دقيقة سابقة عند الحفظ.',
        AppRole.employee => 'لا يرى إلا صفحته في قسم المخازن («ما صُرف لي») ودليل الاستخدام. اربطه بسجله من «الإدارات والموظفون» في المخازن.',
        AppRole.contracts when p.unit == 'contracts_procurement' =>
          'مسؤول مشتريات${p.unitHead ? '، ومدير النظام في المشتريات' : ''}، مع صلاحيات مكتب العقود.',
        _ => null,
      };

  Future<void> _signOutEverywhere() async {
    final ok = await confirmDialog(context,
        title: 'إخراج ${widget.user.displayName} من كل أجهزته؟',
        message: 'يُطلب منه الدخول من جديد على كل جهاز.',
        confirmLabel: 'إخراج');
    if (!ok || !mounted) return;
    await runAction(context, () async {
      final n = await widget.app.revokeUserSessions(widget.user.id);
      if (mounted) showToast(context, 'أُنهيت $n جلسة');
    });
  }

  Future<void> _resetMfa() async {
    final ok = await confirmDialog(context,
        title: 'إلغاء التحقق بخطوتين؟',
        message: 'استخدمه إذا فقد ${widget.user.displayName} هاتفه. يدخل بكلمة المرور ثم يفعّل التحقق من جديد.',
        confirmLabel: 'إلغاء التحقق',
        danger: true);
    if (!ok || !mounted) return;
    await runAction(context, () async {
      final n = await widget.app.resetUserMfa(widget.user.id);
      if (mounted) showToast(context, n > 0 ? 'أُلغي التحقق بخطوتين' : 'لم يكن التحقق مفعّلاً لهذا المستخدم');
    });
  }

  @override
  Widget build(BuildContext context) {
    final sem = Sem.of(context);
    final u = widget.user;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                InitialsAvatar(name: u.displayName, size: 44),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(u.role == null ? 'تفعيل حساب' : 'صلاحيات المستخدم',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(controller: _name, decoration: fieldDeco('الاسم الكامل')),
            const SizedBox(height: 12),
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              textDirection: TextDirection.ltr,
              decoration: fieldDeco('بريد الدخول', helper: 'تغييره فوري، وكلمة المرور تبقى كما هي'),
            ),
            const SizedBox(height: 12),
            SelectField(
              label: 'الجهة',
              value: _entity,
              items: [('', 'اختر الجهة'), for (final e in _entities) (e.key, e.name)],
              onChanged: (v) => setState(() {
                _entity = v;
                final titles = _current?.titles ?? const [];
                if (!titles.any((t) => t.$1 == _title)) _title = titles.isEmpty ? '' : titles.last.$1;
              }),
            ),
            if (_current != null) ...[
              const SizedBox(height: 12),
              SelectField(
                label: 'الصفة',
                value: _title,
                items: [for (final t in _current!.titles) t],
                onChanged: (v) => setState(() => _title = v),
              ),
            ],
            if (_placement case final p?) ...[
              const SizedBox(height: 6),
              Text(p.role.summary, style: TextStyle(color: sem.muted, fontSize: 12.5)),
              if (_hint(p) case final h?) ...[
                const SizedBox(height: 8),
                InfoBanner(
                  level: p.role == AppRole.securityAuditor ? 'warning' : 'info',
                  icon: Icons.info_outline_rounded,
                  text: h,
                ),
              ],
              if (_legacyUnit != null && _initial == (_entity, _title)) ...[
                const SizedBox(height: 8),
                InfoBanner(
                  icon: Icons.account_tree_outlined,
                  text: 'مُسنَد أيضاً إلى ${unitNames[_legacyUnit] ?? _legacyUnit}${_legacyHead ? ' رئيساً' : ''}، ويبقى كذلك ما لم تغيّر جهته.',
                ),
              ],
            ],
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('الحساب مفعّل'),
              subtitle: Text(_active ? 'يدخل المنظومة بصلاحيات دوره' : 'لا يستطيع الدخول، ويُخرج من أجهزته', style: TextStyle(color: sem.muted)),
              value: _active,
              onChanged: (v) => setState(() => _active = v),
            ),
            if (widget.app.v2Ready && u.role != null) ...[
              Divider(color: sem.rule),
              SettingRow(icon: Icons.logout_rounded, title: 'إخراج من كل الأجهزة', subtitle: 'ينهي جلساته المفتوحة فوراً', onTap: _signOutEverywhere),
              SettingRow(
                icon: Icons.phonelink_erase_rounded,
                title: 'إلغاء التحقق بخطوتين',
                subtitle: 'عند فقدان الهاتف',
                danger: true,
                onTap: _resetMfa,
              ),
            ],
            if (_error != null) ...[const SizedBox(height: 8), InfoBanner(text: _error!, level: 'critical')],
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(child: OutlinedButton(onPressed: _busy ? null : () => Navigator.of(context).pop(), child: const Text('إلغاء'))),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: _busy ? null : _save,
                    child: _busy
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(u.role == null ? 'تفعيل' : 'حفظ'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
