import ExamDetailClient from './ExamDetailClient';

// 静态导出（output: export）要求动态路由提供 generateStaticParams。
// 真实考试 ID 运行时才确定，构建期生成一个占位壳页即可：
// 页面为客户端组件，通过 useParams() 在运行时读取真实 ID 并请求后端；
// 应用内 <Link> 客户端导航可访问任意 ID，直接深链由 Nginx try_files 回退到 SPA。
export function generateStaticParams() {
  return [{ id: 'placeholder' }];
}

const ExamDetailPage = () => <ExamDetailClient />;

export default ExamDetailPage;
