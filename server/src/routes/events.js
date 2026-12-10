import { Router } from 'express';
import { incrementOpens } from '../db.js';
import { rateLimit } from '../middleware/rateLimit.js';

export const eventsRouter = Router();

/**
 * POST /api/events/opened
 * Тело: { bid }
 * Приложение сообщает, что пользователь открыл уведомление рассылки (тап по
 * пушу с data.bid). Без токена - это анонимная метрика; считаем open-rate.
 */
// без лимита open-rate накручивался бы скриптом
eventsRouter.post('/opened', rateLimit({ max: 60, windowMs: 60_000 }), (req, res) => {
  const id = Number((req.body || {}).bid);
  if (!Number.isInteger(id) || id <= 0) {
    return res.status(400).json({ error: 'bid обязателен' });
  }
  incrementOpens(id);
  res.json({ ok: true });
});
