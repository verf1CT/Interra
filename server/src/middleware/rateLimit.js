// простой лимит запросов с одного IP за окно, без внешних зависимостей
// (на один инстанс). защищает базу токенов и счётчики от накрутки скриптом
export function rateLimit({ max, windowMs }) {
  const hits = new Map(); // ip -> { count, resetAt }

  // чистим протухшие записи, чтобы Map не рос бесконечно
  setInterval(() => {
    const now = Date.now();
    for (const [ip, rec] of hits) if (now > rec.resetAt) hits.delete(ip);
  }, windowMs).unref?.();

  return (req, res, next) => {
    const ip = req.ip || req.socket?.remoteAddress || 'unknown';
    const now = Date.now();
    const rec = hits.get(ip);
    if (!rec || now > rec.resetAt) {
      hits.set(ip, { count: 1, resetAt: now + windowMs });
      return next();
    }
    if (rec.count >= max) {
      return res.status(429).json({ error: 'Слишком много запросов, попробуйте позже' });
    }
    rec.count++;
    next();
  };
}
