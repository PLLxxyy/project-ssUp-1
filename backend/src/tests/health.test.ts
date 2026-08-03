import { test, describe, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { startTestServer, TestServerHandle } from './testServer';
import { checkMongoHealth } from '../config/database';
import { checkRedisHealth as checkRedis } from '../config/redis';

describe('健康检查端点', () => {
  let handle: TestServerHandle;
  let baseUrl: string;
  let mongoAvailable = false;
  let redisAvailable = false;

  before(async () => {
    handle = await startTestServer();
    baseUrl = handle.baseUrl;
    mongoAvailable = (await checkMongoHealth()).status === 'up';
    redisAvailable = (await checkRedis()).status === 'up';
  });

  after(async () => {
    await handle.stop();
  });

  test('GET /api/health/live 始终返回存活状态（即使依赖不可用）', async () => {
    const res = await fetch(`${baseUrl}/api/health/live`);
    assert.equal(res.status, 200);
    const body: any = await res.json();
    assert.equal(body.status, 'alive');
    assert.ok(body.timestamp);
    assert.equal(typeof body.uptime, 'number');
  });

  test('GET /api/health/ready 真实探测 MongoDB 与 Redis', async () => {
    const res = await fetch(`${baseUrl}/api/health/ready`);
    const body: any = await res.json();
    assert.ok(body.checks, '应包含 checks 字段');
    assert.ok(body.checks.mongodb, '应包含 mongodb 探测结果');
    assert.ok(body.checks.redis, '应包含 redis 探测结果');
    assert.ok(['up', 'down'].includes(body.checks.mongodb.status));
    assert.ok(['up', 'down'].includes(body.checks.redis.status));

    if (mongoAvailable && redisAvailable) {
      assert.equal(res.status, 200);
      assert.equal(body.status, 'ready');
      assert.equal(body.checks.mongodb.status, 'up');
      assert.equal(body.checks.redis.status, 'up');
      assert.equal(typeof body.checks.mongodb.latencyMs, 'number');
      assert.equal(typeof body.checks.redis.latencyMs, 'number');
    } else {
      assert.equal(res.status, 503);
      assert.equal(body.status, 'not_ready');
    }
  });

  test('GET /api/health 返回汇总健康状态', async () => {
    const res = await fetch(`${baseUrl}/api/health`);
    const body: any = await res.json();
    assert.ok(['ok', 'degraded'].includes(body.status));
    assert.ok(body.checks);
    if (mongoAvailable && redisAvailable) {
      assert.equal(res.status, 200);
      assert.equal(body.status, 'ok');
    } else {
      assert.equal(res.status, 503);
      assert.equal(body.status, 'degraded');
    }
  });
});
