/**
 * 健康检查冒烟测试。
 *
 * 验证：
 * 1) 存活探针 /api/health/live 始终返回 200（不依赖外部服务）；
 * 2) 就绪探针 /api/health/ready 在依赖不可用时返回 503 且响应体包含依赖状态，
 *    进程不崩溃（体现降级能力）。
 *
 * 该测试不需要真实的 MongoDB / Redis：故意在无依赖环境下运行，
 * 以验证「依赖不可用时降级且进程不退出」。
 */
import assert from 'node:assert';
import type { AddressInfo } from 'node:net';

// 指向不存在的依赖，确保就绪探针探测到 down 状态但进程不退出。
process.env.MONGODB_URI = 'mongodb://127.0.0.1:1/nonexistent?serverSelectionTimeoutMS=500';
process.env.REDIS_URL = 'redis://127.0.0.1:1';
process.env.NODE_ENV = process.env.NODE_ENV || 'test';

async function main() {
  const { default: app } = await import('../src/app');

  const server = app.listen(0);
  await new Promise<void>((resolve) => server.once('listening', () => resolve()));
  const { port } = server.address() as AddressInfo;
  const base = `http://127.0.0.1:${port}`;

  try {
    // 1) 存活探针
    const liveRes = await fetch(`${base}/api/health/live`);
    assert.strictEqual(liveRes.status, 200, 'liveness 应返回 200');
    const liveBody = await liveRes.json();
    assert.strictEqual(liveBody.status, 'ok', 'liveness status 应为 ok');
    console.log('✓ 存活探针 /api/health/live 返回 200');

    // 2) 就绪探针（依赖不可用 -> 503）
    const readyRes = await fetch(`${base}/api/health/ready`);
    assert.strictEqual(readyRes.status, 503, 'readiness 在依赖不可用时应返回 503');
    const readyBody = await readyRes.json();
    assert.ok(readyBody.dependencies, 'readiness 响应应包含 dependencies 字段');
    assert.strictEqual(readyBody.dependencies.mongodb, 'down', 'mongodb 应为 down');
    assert.strictEqual(readyBody.dependencies.redis, 'down', 'redis 应为 down');
    console.log('✓ 就绪探针 /api/health/ready 在依赖不可用时返回 503 并区分依赖状态');

    // 3) 进程仍然存活：再次请求存活探针成功。
    const liveAgain = await fetch(`${base}/api/health/live`);
    assert.strictEqual(liveAgain.status, 200, '进程应在依赖不可用时保持存活');
    console.log('✓ 依赖不可用时进程未退出，仍可服务存活探针');

    console.log('\n健康检查冒烟测试通过 ✅');
  } finally {
    await new Promise<void>((resolve) => server.close(() => resolve()));
  }
}

main()
  .then(() => process.exit(0))
  .catch((err) => {
    console.error('健康检查冒烟测试失败 ❌:', err);
    process.exit(1);
  });
