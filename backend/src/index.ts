import app from './app';
import { config } from './config';
import { connectDatabase, disconnectDatabase } from './config/database';
import { getRedisClient, disconnectRedis } from './config/redis';
import { setShuttingDown } from './controllers/healthController';

const SHUTDOWN_TIMEOUT_MS = 10000;

const startServer = async (): Promise<void> => {
  // 数据库或缓存不可用时服务降级运行，进程不退出，由就绪探针反映真实状态
  await connectDatabase();
  getRedisClient();

  const server = app.listen(config.port, () => {
    console.log(`服务器运行在端口 ${config.port}`);
    console.log(`环境: ${config.nodeEnv}`);
  });

  server.on('error', (error) => {
    console.error('服务器启动失败:', error);
    process.exit(1);
  });

  let shuttingDown = false;

  const gracefulShutdown = (signal: string): void => {
    if (shuttingDown) return;
    shuttingDown = true;

    console.log(`收到 ${signal} 信号，开始优雅停机...`);
    // 就绪探针立即置为不可用，避免新流量接入
    setShuttingDown(true);

    // 停止接收新连接，等待在途请求处理完成
    server.close(async () => {
      try {
        await disconnectDatabase();
        await disconnectRedis();
        console.log('数据库与缓存连接已关闭，进程退出');
        process.exit(0);
      } catch (error) {
        console.error('关闭数据库或缓存连接失败:', error);
        process.exit(1);
      }
    });

    // 立即释放空闲的 keep-alive 连接，在途请求不受影响
    server.closeIdleConnections();

    // 超时仍未关闭则强制退出
    setTimeout(() => {
      console.error(`优雅停机超过 ${SHUTDOWN_TIMEOUT_MS}ms，强制退出`);
      process.exit(1);
    }, SHUTDOWN_TIMEOUT_MS).unref();
  };

  process.on('SIGTERM', () => gracefulShutdown('SIGTERM'));
  process.on('SIGINT', () => gracefulShutdown('SIGINT'));
};

startServer().catch((error) => {
  console.error('服务器启动失败:', error);
  process.exit(1);
});
