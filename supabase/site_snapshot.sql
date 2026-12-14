-- 버거뉴스 웹 페이지가 읽는 데이터. Supabase SQL Editor에서 한 번 실행한다.
-- 한 행(id = 'current')에 현재 신메뉴 카드 전체를 담는다. 매일 실행이 이 행을 덮어쓴다.

create table if not exists public.site_snapshot (
  id text primary key,
  payload jsonb not null,
  updated_at timestamptz not null default now()
);

-- 페이지(공개 키)는 읽기만 할 수 있다. 쓰기 정책이 없으므로 공개 키로는 수정·삭제할 수 없다.
alter table public.site_snapshot enable row level security;

drop policy if exists "site_snapshot_public_read" on public.site_snapshot;
create policy "site_snapshot_public_read"
  on public.site_snapshot for select
  to anon
  using (true);

grant select on public.site_snapshot to anon;
grant select, insert, update on public.site_snapshot to service_role;
