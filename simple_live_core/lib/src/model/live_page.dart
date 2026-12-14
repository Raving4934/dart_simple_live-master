/// 一次列表请求的结果；是否继续由数据源决定，调用方不能用非空列表推断。
class LivePage<T> {
  final List<T> items;
  final bool hasMore;

  const LivePage({required this.items, required this.hasMore});
}
