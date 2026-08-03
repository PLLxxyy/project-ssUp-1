import './env-degraded';
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import type { Server } from 'node:http';
import app from '../src/app';
import { connectDatabase, disconnectDatabase } from '../src/config/database';
import { getRedisClient, disconnectRedis } from '../src/config/redis';

let server: Server;
let baseUrl: string;

before(async () => {
  // 连接失败不应抛出，进程不应退出（降级运行）
  await connectDatabase();
  getRedisClient();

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

test('依赖不可用时进程不退出且服务可响应', async () => {
  const res = await fetch(`${baseUrl}/api/health/live`);
  assert.equal(res.status, 200);
});

test('存活探针在依赖不可用时仍返回 200', async () => {
  const res = await fetch(`${baseUrl}/api/health/live`);
  assert.equal(res.status, 200);
  const body = await res.json();
  assert.equal(body.status, 'ok');
});

test('就绪探针在依赖不可用时返回 503 并标记依赖降级', async () => {
  const res = await fetch(`${baseUrl}/api/health/ready`);
  assert.equal(res.status, 503);
  const body = await res.json();
  assert.equal(body.status, 'degraded');
  assert.equal(body.dependencies.mongodb, 'down');
  assert.equal(body.dependencies.redis, 'down');
});

test('综合健康端点始终返回 200 并如实反映依赖状态', async () => {
  const res = await fetch(`${baseUrl}/api/health`);
  assert.equal(res.status, 200);
  const body = await res.json();
  assert.equal(body.status, 'degraded');
  assert.equal(body.dependencies.mongodb, 'down');
  assert.equal(body.dependencies.redis, 'down');
});
