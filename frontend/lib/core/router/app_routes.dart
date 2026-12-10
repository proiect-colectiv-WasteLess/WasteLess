abstract final class AppRoutes {
  static const String welcome = '/';
  static const String login = '/login';
  static const String register = '/register';
  static const String roleSelection = '/role-selection';
  static const String businessDashboard = '/business';
  static const String businessDetails = '/business/details';
  static const String createOffer = '/business/create-offer';

  // Customer ("I'm hungry") flow.
  static const String customerHome = '/customer';
  static const String customerProduct = '/customer/product';
  static const String customerCart = '/customer/cart';
  static const String customerCheckout = '/customer/checkout';
  static const String customerSuccess = '/customer/success';
  static const String customerNotifications = '/customer/notifications';
}
