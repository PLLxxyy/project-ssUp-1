import mongoose from 'mongoose';
import { config } from './index';

export const connectDatabase = async (): Promise<void> => {
  try {
    await mongoose.connect(config.mongodbUri);
    console.log('MongoDB 连接成功');
  } catch (error) {
    console.error('MongoDB 初始连接失败，将在后台持续重试:', error);
  }
};

export const disconnectDatabase = async (): Promise<void> => {
  try {
    await mongoose.disconnect();
    console.log('MongoDB 连接已关闭');
  } catch (error) {
    console.error('关闭 MongoDB 连接时出错:', error);
  }
};

mongoose.connection.on('connected', () => {
  console.log('MongoDB 已连接');
});

mongoose.connection.on('disconnected', () => {
  console.warn('MongoDB 连接断开，驱动将自动重试连接...');
});

mongoose.connection.on('reconnected', () => {
  console.log('MongoDB 已重新连接');
});

mongoose.connection.on('error', (err) => {
  console.error('MongoDB 连接错误（驱动将自动重试）:', err.message);
});
