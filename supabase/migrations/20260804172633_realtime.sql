-- Realtime per il post aperto (T10): insert di commenti/reazioni.
-- Nota: le DELETE filtrate richiederebbero replica identity full — non necessario,
-- il client re-fetcha su qualunque evento.
alter publication supabase_realtime add table public.comments, public.reactions;
