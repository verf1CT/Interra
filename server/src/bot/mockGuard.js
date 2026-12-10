// без BILLING_API_URL бот работает на заглушке и показывает выдуманный баланс,
// тариф и заявки как будто это данные того, кто пишет. живым абонентам такое
// показывать нельзя, поэтому заглушка - только для симулятора, тестов и демо
// с явным BOT_ALLOW_MOCK=1
export const mockAllowed = (engine) =>
  !engine.billing.isMock || process.env.BOT_ALLOW_MOCK === '1';

export function exitIfMock(engine) {
  if (mockAllowed(engine)) return;
  console.error(
    'Бот не запущен: BILLING_API_URL не задан, и абоненты увидели бы данные заглушки как свои.\n' +
      'Задайте BILLING_API_URL или, для демо, BOT_ALLOW_MOCK=1'
  );
  process.exit(1);
}
