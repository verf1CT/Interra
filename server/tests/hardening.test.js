import { describe, it, expect, afterEach } from 'vitest';
import express from 'express';
import { isDeadTokenError } from '../src/fcm.js';
import { requireWebhookSecret } from '../src/middleware/auth.js';
import { rateLimit } from '../src/middleware/rateLimit.js';
import { BotEngine } from '../src/bot/botEngine.js';
import { mockAllowed } from '../src/bot/mockGuard.js';
import { botRouter } from '../src/routes/bot.js';

async function call(app, path, { headers = {}, body } = {}) {
  const server = app.listen(0);
  const { port } = server.address();
  try {
    const res = await fetch(`http://127.0.0.1:${port}${path}`, {
      method: 'POST',
      headers: { 'content-type': 'application/json', ...headers },
      body: JSON.stringify(body ?? {}),
    });
    return res.status;
  } finally {
    server.close();
  }
}

const appWith = (...mw) => {
  const app = express();
  app.use(express.json());
  app.post('/x', ...mw, (req, res) => res.json({ ok: true }));
  return app;
};

describe('fcm: какие токены удалять', () => {
  it('удаляет только мёртвые токены', () => {
    expect(isDeadTokenError('messaging/registration-token-not-registered')).toBe(true);
    expect(isDeadTokenError('messaging/invalid-registration-token')).toBe(true);
  });
  it('битое сообщение не повод удалять токен', () => {
    expect(isDeadTokenError('messaging/invalid-argument')).toBe(false);
    expect(isDeadTokenError(undefined)).toBe(false);
  });
});

describe('секрет вебхука', () => {
  afterEach(() => delete process.env.BOT_WEBHOOK_SECRET);

  it('без секрета в env вебхук выключен', async () => {
    expect(await call(appWith(requireWebhookSecret), '/x')).toBe(503);
  });
  it('чужой секрет - 401, свой в заголовке или в адресе - пропускает', async () => {
    process.env.BOT_WEBHOOK_SECRET = 's3cret';
    const app = appWith(requireWebhookSecret);
    expect(await call(app, '/x', { headers: { 'x-telegram-bot-api-secret-token': 'nope' } })).toBe(401);
    expect(await call(app, '/x', { headers: { 'x-telegram-bot-api-secret-token': 's3cret' } })).toBe(200);
    expect(await call(app, '/x', { headers: { 'x-max-bot-api-secret': 's3cret' } })).toBe(200);
    expect(await call(app, '/x?secret=s3cret')).toBe(200);
  });
});

describe('роуты бота', () => {
  const app = express();
  app.use(express.json());
  app.use('/api/bot', botRouter);

  it('simulate без админ-токена закрыт', async () => {
    expect(await call(app, '/api/bot/simulate', { body: { action: 'start' } })).toBe(401);
    expect(
      await call(app, '/api/bot/simulate', {
        headers: { authorization: 'Bearer test-token' },
        body: { action: 'start' },
      })
    ).toBe(200);
  });
});

describe('лимит запросов', () => {
  it('после max запросов отвечает 429', async () => {
    const app = appWith(rateLimit({ max: 2, windowMs: 60_000 }));
    expect(await call(app, '/x')).toBe(200);
    expect(await call(app, '/x')).toBe(200);
    expect(await call(app, '/x')).toBe(429);
  });
});

describe('сессии бота', () => {
  it('старые сессии вычищаются, свежие остаются', () => {
    const engine = new BotEngine({ sessionTtlMs: 1000 });
    engine.getSession('old').touchedAt = Date.now() - 5000;
    engine.getSession('fresh');
    engine.sweepSessions();
    expect(engine.sessions.has('old')).toBe(false);
    expect(engine.sessions.has('fresh')).toBe(true);
  });
});

describe('заглушка биллинга', () => {
  afterEach(() => delete process.env.BOT_ALLOW_MOCK);

  it('живой бот на заглушке запрещён без явного флага', () => {
    const engine = new BotEngine();
    expect(engine.billing.isMock).toBe(true);
    expect(mockAllowed(engine)).toBe(false);
    process.env.BOT_ALLOW_MOCK = '1';
    expect(mockAllowed(engine)).toBe(true);
  });
});
