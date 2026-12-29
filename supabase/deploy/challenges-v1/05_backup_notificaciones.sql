-- Solo lectura; exportar TODOS los resultados antes de autorizar un rollback.
-- Contiene datos sensibles de todos los destinatarios. Guardar fuera del repositorio.
SELECT id, game_state_id, recipient_user_id, event_type, title, message, created_at,
       read_at, related_event_type, related_event_id, related_event_data
FROM private.game_notifications
ORDER BY created_at, id;
