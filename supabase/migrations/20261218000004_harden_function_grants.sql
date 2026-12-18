-- =====================================================================
-- Chat Them — تقفيل صلاحيات الدوال (بعد فحص الأمان بتاع Supabase)
-- في Postgres أي دالة جديدة بتاخد صلاحية تشغيل لـ public تلقائيًا،
-- يعني ممكن تتنادي من الـ API على /rest/v1/rpc/... حتى لو مش معمولة لكده.
-- =====================================================================

-- دوال التريجرز: بتشتغل لوحدها مع الإدخال/التعديل، ومحدش محتاج يناديها من الـ API
-- (التريجر بيشتغل حتى لو الصلاحية دي اتشالت، فمفيش أي حاجة هتبوظ)
revoke execute on function public.broadcast_message()    from public, anon, authenticated;
revoke execute on function public.broadcast_receipt()    from public, anon, authenticated;
revoke execute on function public.broadcast_membership() from public, anon, authenticated;
revoke execute on function public.broadcast_note_op()    from public, anon, authenticated;
revoke execute on function public.broadcast_reaction()   from public, anon, authenticated;
revoke execute on function public.notify_new_message()   from public, anon, authenticated;

-- دوال الصلاحيات بتتنادي من جوه الـ RLS بصلاحية المستخدم المسجل،
-- فلازم authenticated يفضل معاه صلاحية التشغيل، بس الزائر (anon) مالوش لازمة بيها
revoke execute on function public.is_member(uuid)        from public, anon;
revoke execute on function public.is_admin(uuid)         from public, anon;
revoke execute on function public.can_access_topic(text) from public, anon;
grant  execute on function public.is_member(uuid)        to authenticated;
grant  execute on function public.is_admin(uuid)         to authenticated;
grant  execute on function public.can_access_topic(text) to authenticated;
