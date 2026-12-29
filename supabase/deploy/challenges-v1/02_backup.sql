-- SOLO LECTURA. Con el tráfico pausado, seleccionar y ejecutar cada SELECT por separado.
-- Exportar ambos resultados COMPLETOS a almacenamiento privado.
-- Contienen datos sensibles: no compartir, versionar ni pegar en el chat.
SELECT id, data, updated_at
FROM public.game_state
WHERE id = 'neo_main';

SELECT game_state_id, user_id, operation, request_id, request_payload, response, created_at
FROM private.game_rpc_receipts
WHERE game_state_id = 'neo_main'
ORDER BY created_at, user_id, operation, request_id;
