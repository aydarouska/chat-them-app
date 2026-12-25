-- =====================================================================
-- Chat Them — بروفايل شات لحساب معمول من تطبيق تاني على نفس المشروع
-- الشات وتطبيق الحجز بيشاركوا نفس جدول الدخول auth.users. اللي عمل حسابه من تطبيق الحجز
-- التريجر مابيعملوش بروفايل شات، فأول ما يدخل الشات بنعمله واحد هنا.
-- =====================================================================
create or replace function public.chat_ensure_profile()
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  -- اسم مؤقت من أول 8 حروف من الـ id، نفس طريقة chat_handle_new_user
  v_username text := 'user_' || substr(replace(auth.uid()::text, '-', ''), 1, 8);
begin
  if auth.uid() is null then
    raise exception 'not authenticated';
  end if;
  insert into public.chat_profiles (id, username, display_name)
  values (auth.uid(), v_username, v_username)
  -- البروفايل موجود بالفعل (الحالة العادية) => مانعملش حاجة
  on conflict (id) do nothing;
end;
$$;

-- للمستخدم اللي داخل بحسابه بس
revoke all on function public.chat_ensure_profile() from public, anon;
grant execute on function public.chat_ensure_profile() to authenticated;
