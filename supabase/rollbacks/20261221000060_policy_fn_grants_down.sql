-- تراجع الترحيل 60: يعيد حجب engineer_form (يعيد عطل قراءة المهندسين المكلّفين).
revoke execute on function public.engineer_form(text) from public, anon, authenticated;
