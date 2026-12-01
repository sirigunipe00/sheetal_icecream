class OrderNotification {
  const OrderNotification({
    required this.id,
    required this.orderId,
    required this.recipientRole,
    required this.eventType,
    required this.title,
    required this.body,
    required this.isRead,
    required this.createdAt,
    this.warehouseId,
  });

  final String id;
  final String orderId;
  final String? warehouseId;
  final String recipientRole;
  final String eventType;
  final String title;
  final String body;
  final bool isRead;
  final DateTime createdAt;

  factory OrderNotification.fromMap(Map<String, dynamic> map) {
    return OrderNotification(
      id: map['id']?.toString() ?? '',
      orderId: map['order_id']?.toString() ?? '',
      warehouseId: map['warehouse_id']?.toString(),
      recipientRole: map['recipient_role']?.toString() ?? 'admin',
      eventType: map['event_type']?.toString() ?? 'update',
      title: map['title']?.toString() ?? 'Order update',
      body: map['body']?.toString() ?? '',
      isRead: map['is_read'] == true,
      createdAt:
          DateTime.tryParse(map['created_at']?.toString() ?? '')?.toLocal() ??
              DateTime.now(),
    );
  }
}
