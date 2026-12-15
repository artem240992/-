import 'yandex_disk_api.dart';
import 'token_storage.dart';

/// Простейший локатор сервисов: один экземпляр YandexDiskApi на всё
/// приложение. Создаётся один раз, переиспользуется из любого места.
class ServiceLocator {
  ServiceLocator._();
  static final ServiceLocator instance = ServiceLocator._();

  late final YandexDiskApi yandexDiskApi = YandexDiskApi(
    tokenProvider: () => TokenStorage.read(),
  );
}
