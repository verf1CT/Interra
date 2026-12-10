import { timingSafeEqual, createHash } from 'node:crypto';
import { config } from '../config.js';

// сравниваем sha256-хеши (одинаковая длина буферов - требование
// timingSafeEqual), чтобы сравнение шло за постоянное время
const sha = (s) => createHash('sha256').update(s, 'utf8').digest();

/**
 * вебхуки бота: телеграм и макс шлют секрет, заданный при подписке, в своём
 * заголовке; для ручной настройки подходит и ?secret= в адресе. без
 * BOT_WEBHOOK_SECRET вебхуки выключены - боты и так работают long polling'ом,
 * а открытый вебхук позволял любому слать боту поддельные апдейты
 */
export function requireWebhookSecret(req, res, next) {
  const secret = process.env.BOT_WEBHOOK_SECRET || '';
  if (!secret) return res.status(503).json({ error: 'вебхуки бота выключены' });
  const got =
    req.get('x-telegram-bot-api-secret-token') ||
    req.get('x-max-bot-api-secret') ||
    String(req.query.secret || '');
  if (!timingSafeEqual(sha(got), sha(secret))) {
    return res.status(401).json({ error: 'неверный секрет вебхука' });
  }
  next();
}

/**
 * простая защита админ-эндпоинтов через bearer-токен (ADMIN_TOKEN).
 * Заголовок: Authorization: Bearer <ADMIN_TOKEN>
 */
export function requireAdmin(req, res, next) {
  if (!config.adminToken) {
    return res.status(503).json({ error: 'ADMIN_TOKEN не настроен на сервере' });
  }
  const header = req.get('authorization') || '';
  const token = header.startsWith('Bearer ') ? header.slice(7) : header;
  if (!timingSafeEqual(sha(token), sha(config.adminToken))) {
    return res.status(401).json({ error: 'Неверный админ-токен' });
  }
  next();
}
