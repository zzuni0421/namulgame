-- Namulgame avatar shop expansion
-- Run once in Supabase SQL Editor after namulgame-social.sql.
insert into public.avatar_items(item_id,item_name,category,price,asset_key,rarity,enabled) values
('body_mint','민트 바디','body',700,'body_mint','rare',true),
('body_lavender','라벤더 바디','body',900,'body_lavender','epic',true),
('head_cat','고양이 머리','head',650,'head_cat','rare',true),
('head_fox','여우 머리','head',850,'head_fox','epic',true),
('outfit_night','별빛 파자마','outfit',1100,'outfit_night','epic',true),
('outfit_explorer','숲 탐험가 의상','outfit',1400,'outfit_explorer','epic',true),
('wings_sky','하늘 날개','accessory',1800,'wings_sky','epic',true),
('wand_star','별빛 지팡이','accessory',2200,'wand_star','legendary',true)
on conflict(item_id) do update set item_name=excluded.item_name,category=excluded.category,price=excluded.price,asset_key=excluded.asset_key,rarity=excluded.rarity,enabled=excluded.enabled;
