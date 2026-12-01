import '../core/localization/locale_controller.dart';
import '../l10n/app_localizations.dart';
import 'dart:async';
import '../core/notifications/push_notifications.dart';
import '../core/network/token_storage.dart';
import '../features/user/notification/bloc/notification_event.dart';
import 'package:flutter/material.dart';
import '../data/repositories/ai_chatbot_repository.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../core/network/api_client.dart';
import '../core/network/api_config.dart';
import '../core/theme/app_theme.dart';
import '../data/datasources/remote/review_remote_data_source.dart';
import '../data/repositories/auth_repository.dart';
import '../data/repositories/booking_repository.dart';
import '../data/repositories/booking_receipt_repository.dart';
import '../data/repositories/cargo_repository.dart';
import '../data/repositories/luggage_repository.dart';
import '../data/repositories/notification_repository.dart';
import '../data/repositories/seat_repository.dart';
import '../data/repositories/trip_repository.dart';
import '../features/user/my_bookings/bloc/my_tickets_bloc.dart';
import '../features/user/notification/bloc/notification_bloc.dart';
import '../features/user/profile/bloc/auth_bloc.dart';
import '../features/user/profile/bloc/auth_event.dart';
import '../features/user/profile/bloc/auth_state.dart';
import '../core/network/support_chat_socket.dart';
import '../data/repositories/support_chat_repository.dart';
import '../features/user/support_chat/bloc/support_chat_cubit.dart';
import 'routes.dart';

final _pushMessengerKey = GlobalKey<ScaffoldMessengerState>();

class VexGoApp extends StatelessWidget {
  const VexGoApp({super.key});

  @override
  Widget build(BuildContext context) {
    final bool isDemo = ApiConfig.isDemoMode;

    return MultiRepositoryProvider(
      providers: [
        RepositoryProvider<AiChatbotRepository>(
          create: (_) => RealAiChatbotRepository(),
        ),
        RepositoryProvider<BookingReceiptRepository>(
          create: (_) => BookingReceiptRepository.forCurrentMode(),
        ),
        RepositoryProvider<TripRepository>(
          create: (context) =>
              isDemo ? MockTripRepository() : RealTripRepository(),
        ),
        RepositoryProvider<SeatRepository>(
          create: (context) =>
              isDemo ? MockSeatRepository() : RealSeatRepository(),
        ),
        RepositoryProvider<BookingRepository>(
          create: (context) =>
              isDemo ? MockBookingRepository() : RealBookingRepository(),
        ),
        RepositoryProvider<AuthRepository>(
          create: (context) =>
              isDemo ? MockAuthRepository() : RealAuthRepository(),
        ),
        RepositoryProvider<NotificationRepository>(
          create: (context) => isDemo
              ? MockNotificationRepository()
              : RealNotificationRepository(),
        ),
        RepositoryProvider<CargoRepository>(
          create: (_) => RealCargoRepository(),
        ),
        RepositoryProvider<LuggageRepository>(
          create: (context) => RealLuggageRepository(
            cargoRepository: context.read<CargoRepository>(),
          ),
        ),
        RepositoryProvider<ReviewRemoteDataSource>(
          create: (_) => ReviewRemoteDataSourceImpl(client: ApiClient()),
        ),
      ],
      child: MultiBlocProvider(
        providers: [
          BlocProvider<SupportChatCubit>(
            create: (_) => SupportChatCubit(
              repository: RealSupportChatRepository(),
              socket: SupportChatSocket(),
            ),
          ),
          BlocProvider<MyTicketsBloc>(
            create: (context) => MyTicketsBloc(
              bookingRepository: context.read<BookingRepository>(),
              authenticated: false,
            ),
          ),
          BlocProvider<AuthBloc>(
            create: (context) =>
                AuthBloc(authRepository: context.read<AuthRepository>())
                  ..add(const CheckAuthStatusEvent()),
          ),
          BlocProvider<NotificationBloc>(
            create: (context) => NotificationBloc(
              notificationRepository: context.read<NotificationRepository>(),
              authenticated: false,
            ),
          ),
        ],
        child: _SessionSynchronization(
          child: ValueListenableBuilder<Locale>(
            valueListenable: LocaleController.instance,
            builder: (context, locale, _) => MaterialApp.router(
              locale: locale,
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              scaffoldMessengerKey: _pushMessengerKey,
              onGenerateTitle: (context) =>
                  context.l10n.uiVexgoOnlineBusBooking,
              debugShowCheckedModeBanner: false,
              theme: AppTheme.lightTheme,
              routerConfig: AppRoutes.router,
            ),
          ),
        ),
      ),
    );
  }
}

class _SessionSynchronization extends StatefulWidget {
  final Widget child;
  const _SessionSynchronization({required this.child});
  @override
  State<_SessionSynchronization> createState() =>
      _SessionSynchronizationState();
}

class _SessionSynchronizationState extends State<_SessionSynchronization>
    with WidgetsBindingObserver {
  StreamSubscription<AuthState>? _subscription;
  StreamSubscription<PushSignal>? _pushSubscription;
  String? _previousSession;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final auth = context.read<AuthBloc>();
    _synchronize(auth.state);
    _subscription = auth.stream.listen(_synchronize);
    _pushSubscription = PushNotificationsService.instance.signals.listen((
      signal,
    ) {
      if (!mounted ||
          signal.sessionVersion != TokenStorage.sessionVersion ||
          !auth.state.isAuthenticated) {
        return;
      }
      context.read<NotificationBloc>().add(const LoadNotificationsEvent());
      if (signal.opened) {
        AppRoutes.router.go(AppRoutes.notifications);
      } else {
        _pushMessengerKey.currentState?.showSnackBar(
          SnackBar(
            content: Text(LocaleController.strings.uiYouHaveANewTicketUpdate),
          ),
        );
      }
    });
  }

  void _synchronize(AuthState state) {
    final key = state.isAuthenticated
        ? state.user!.taiKhoanId.toString()
        : null;
    if (key != _previousSession) {
      final version = TokenStorage.sessionVersion;
      unawaited(
        PushNotificationsService.instance
            .setSession(state.isAuthenticated ? state.user!.taiKhoanId : null)
            .then((enabled) {
              if (mounted &&
                  version == TokenStorage.sessionVersion &&
                  context.read<AuthBloc>().state.user?.taiKhoanId ==
                      state.user?.taiKhoanId) {
                context.read<AuthBloc>().add(
                  HydratePushPreferenceEvent(enabled),
                );
              }
            })
            .catchError((Object _) {}),
      );
    }
    context.read<MyTicketsBloc>().setSession(key);
    context.read<SupportChatCubit>().setSession(key);
    context.read<NotificationBloc>().setSession(key);
    if (_previousSession != null && key != _previousSession) {
      AppRoutes.router.go(AppRoutes.home);
    }
    _previousSession = key;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pushSubscription?.cancel();
    _subscription?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(PushNotificationsService.instance.refreshRegistration());
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
