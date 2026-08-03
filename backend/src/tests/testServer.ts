import http from 'http';
import './setup';
import app from '../app';
import { connectDatabase, disconnectDatabase } from '../config/database';
import { getRedisClient, disconnectRedis } from '../config/redis';

export type TestServerHandle = {
  baseUrl: string;
  stop: () => Promise<void>;
};

export const startTestServer = async (): Promise<TestServerHandle> => {
  await connectDatabase();

  try {
    getRedisClient();
  } catch {
    // redis 不可用时测试仍可运行，ready 用例将断言降级状态
  }

  const server = http.createServer(app);
  await new Promise<void>((resolve, reject) => {
    server.once('error', reject);
    server.listen(0, () => resolve());
  });

  const address = server.address();
  if (!address || typeof address === 'string') {
    throw new Error('无法获取测试服务器地址');
  }

  const baseUrl = `http://127.0.0.1:${address.port}`;

  const stop = async () => {
    await new Promise<void>((resolve, reject) => {
      server.close((err) => (err ? reject(err) : resolve()));
    });
    try {
      await disconnectRedis();
    } catch {
      // ignore
    }
    await disconnectDatabase();
  };

  return { baseUrl, stop };
};
