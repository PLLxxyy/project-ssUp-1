import TakeExamClient from './TakeExamClient';

// 静态导出：构建期生成占位壳页，运行时由客户端 useParams() 读取真实考试 ID。
export function generateStaticParams() {
  return [{ id: 'placeholder' }];
}

const TakeExamPage = () => <TakeExamClient />;

export default TakeExamPage;
