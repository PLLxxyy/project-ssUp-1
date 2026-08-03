import { test, describe, after } from 'node:test';
import assert from 'node:assert/strict';
import './degradationSetup';
import http from 'http';
import app from '../app';
import { getRedisClient } from '../config/redis';
import { connectDatabase, disconnectDatabase } from '../config/database';

after(async () => {
  try {
    const client = getRedisClient();
    client.disconnect();
  } catch {
    // ignore
  }
  try {
    await disconnectDatabase();
  } catch {
    // ignore
  }
});

describe('依赖不可用时降级且进程不退出', () => {
  test('live 返回 200，ready 返回 503 且 MongoDB/Redis 标记为 down', async () => {
    await connectDatabase();
    try {
      getRedisClient();
    } catch {
      // ignore
    }

    const server = http.createServer(app);
    await new Promise<void>((resolve) => server.listen(0, () => resolve()));
    const addr = server.address() as { port: number };
    const base = `http://127.0.0.1:${addr.port}`;

    try {
      const live = await fetch(`${base}/api/health/live`);
      const liveBody: any = await live.json();
      assert.equal(live.status, 200);
      assert.equal(liveBody.status, 'alive');

      await new Promise((r) => setTimeout(r, 1500));

      const ready = await fetch(`${base}/api/health/ready`);
      const readyBody: any = await ready.json();
      assert.equal(ready.status, 503);
      assert.equal(readyBody.status, 'not_ready');
      assert.equal(readyBody.checks.mongodb.status, 'down');
      assert.equal(readyBody.checks.redis.status, 'down');
    } finally {
      await new Promise<void>((resolve) => server.close(() => resolve()));
    }
  });
});
