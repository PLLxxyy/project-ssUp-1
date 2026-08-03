/** @type {import('next').NextConfig} */
const isDev = process.env.NODE_ENV === 'development';

const nextConfig = {
  // 静态导出：产出 out/ 供 Nginx 托管（frontend/Dockerfile 依赖该目录）。
  output: 'export',
  trailingSlash: true,
  images: {
    unoptimized: true,
  },
  // rewrites 仅在本地开发（next dev）时生效，用于把 /api 代理到本地后端；
  // 静态导出模式不支持 rewrites，生产环境由 Nginx 反向代理 /api/ 到后端。
  ...(isDev
    ? {
        async rewrites() {
          return [
            {
              source: '/api/:path*',
              destination: 'http://localhost:3003/:path*',
            },
          ];
        },
      }
    : {}),
};

module.exports = nextConfig;
