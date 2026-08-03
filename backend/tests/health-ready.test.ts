import './env-ready';
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import type { Server } from 'node:http';
import app from '../src/app';
import { connectDatabase, disconnectDatabase, pingDatabase } from '../src/config/database';
import { getRedisClient, disconnectRedis, pingRedis } from '../src/config/redis';

let server: Server;
let baseUrl: string;

before(async () => {
  await connectDatabase();
  getRedisClient();

  // 等待两个依赖真实可达，避免依赖启动时序导致的偶发失败
  const deadline = Date.now() + 15000;
  let mongoUp = false;
  let redisUp = false;
  while (Date.now() < deadline && !(mongoUp && redisUp)) {
    [mongoUp, redisUp] = await Promise.all([pingDatabase(), pingRedis()]);
    if (!(mongoUp && redisUp)) {
      await new Promise((resolve) => setTimeout(resolve, 300));
    }
  }
  assert.ok(mongoUp, 'MongoDB 未就绪，请先启动依赖或设置 TEST_MONGODB_URI');
  assert.ok(redisUp, 'Redis 未就绪，请先启动依赖或设置 TEST_REDIS_URL');

  server = app.listen(0);
  await new Promise<void>((resolve) => server.once('listening', resolve));
  const address = server.address();
  assert.ok(address && typeof address === 'object');
  baseUrl = `http://127.0.0.1:${address.port}`;
});

after(async () => {
  server.closeIdleConnections();
  await new Promise<void>((resolve) => server.close(() => resolve()));
  await disconnectDatabase();
  await disconnectRedis();
});

test('依赖可用时就绪探针返回 200', async () => {
  const res = await fetch(`${baseUrl}/api/health/ready`);
  assert.equal(res.status, 200);
  const body = await res.json();
  assert.equal(body.status, 'ok');
  assert.equal(body.dependencies.mongodb, 'up');
  assert.equal(body.dependencies.redis, 'up');
});

test('存活探针返回 200', async () => {
  const res = await fetch(`${baseUrl}/api/health/live`);
  assert.equal(res.status, 200);
  const body = await res.json();
  assert.equal(body.status, 'ok');
});

test('综合健康端点反映依赖可用', async () => {
  const res = await fetch(`${baseUrl}/api/health`);
  assert.equal(res.status, 200);
  const body = await res.json();
  assert.equal(body.status, 'ok');
  assert.equal(body.dependencies.mongodb, 'up');
  assert.equal(body.dependencies.redis, 'up');
});
