#if os(iOS)
import AVKit

/// Lifetime of a PiP controller and the layer attached to its scene.
@available(iOS 14.2, *)
public final class VideoPictureInPicture: NSObject, AVPictureInPictureControllerDelegate {
  public var onStarted: (() -> Void)?
  public var onStopped: (() -> Void)?
  public var onRestore: ((@escaping (Bool) -> Void) -> Void)?
  private let player: (Int64) -> AVPlayer?

  /// Включать ли PiP при уходе приложения в фон
  private var isAutoPipEnabled: Bool = false

  ///
  private var pipController: AVPictureInPictureController?

  /// Контейнер для AVPlayerLayer: для PiP слой обязан быть в иерархии окна
  private var containerView: UIView?

  /// Слой, с которым работает контроллер PiP
  private var playerLayer: AVPlayerLayer?

  /// KVO за isPictureInPicturePossible — запуск PiP, когда контент сменился
  /// уже в фоне
  private var pipPossibleObservation: NSKeyValueObservation?

  /// AVPlayer, отцепленный от слоя на время фона без PiP; возвращается на
  /// место при выходе на передний план
  private var detachedPlayer: AVPlayer?

  /// `true`, пока идёт программный `close()`.
  ///
  /// AVPictureInPictureController зовёт
  /// `restoreUserInterfaceForPictureInPictureStopWithCompletionHandler` и на
  /// системную кнопку возврата, и на программный `stopPictureInPicture()`;
  /// системный крестик — не зовёт. Без флага программное закрытие неотличимо
  /// от возврата: Flutter получал бы `onRestore` и разворачивал экран плеера.
  /// Флаг подавляет `onRestore`, оставляя только `didStopPictureInPicture` →
  /// `onStopped`.
  private var isClosingProgrammatically: Bool = false

  private let windowProvider: () -> UIWindow?

  public init(player: @escaping (Int64) -> AVPlayer?, windowProvider: @escaping () -> UIWindow?) {
    self.player = player
    self.windowProvider = windowProvider
    super.init()
  }

  deinit {
    dispose()
  }

  /// Флаг автоматического PiP
  public func auto(enabled: Bool) {
    isAutoPipEnabled = enabled
    pipController?.canStartPictureInPictureAutomaticallyFromInline = enabled
  }

  /// Поддерживается ли PiP на устройстве
  public func isAvailable() -> Bool {
    AVPictureInPictureController.isPictureInPictureSupported()
  }

  /// Открывает PiP для уже настроенного плеера
  public func open() {
    guard let controller = pipController else {
      NSLog("[PiP] open: no pipController")
      return
    }

    guard !controller.isPictureInPictureActive else {
      return
    }

    if controller.isPictureInPicturePossible {
      controller.startPictureInPicture()
    } else {
      startPipWhenPossible()
    }
  }

  /// Настраивает PiP для плеера video_player с идентификатором playerId:
  /// создаёт AVPlayerLayer от его AVPlayer и AVPictureInPictureController
  public func setup(playerId: Int64) -> Bool {
    /// Прежняя настройка снимается целиком
    dispose()

    guard AVPictureInPictureController.isPictureInPictureSupported() else {
      NSLog("[PiP] PiP is not supported on this device")
      return false
    }

    guard let window = windowProvider() else {
      NSLog("[PiP] Scene window is not available")
      return false
    }

    guard let avPlayer = player(playerId) else {
      NSLog("[PiP] Failed to get AVPlayer for playerId: \(playerId)")
      return false
    }


    /// Слой от общего AVPlayer: несколько слоёв делят один плеер
    let layer = AVPlayerLayer(player: avPlayer)
    layer.frame = CGRect(x: 0, y: 0, width: 2, height: 2)
    layer.videoGravity = .resizeAspect
    playerLayer = layer

    /// Контейнер 2×2 за верхним краем экрана по центру: контроллеру нужен
    /// слой в иерархии окна, а анимация открытия PiP идёт из естественной
    /// точки
    let windowWidth = window.bounds.width
    let viewSize: CGFloat = 2
    let view = UIView(frame: CGRect(
      x: (windowWidth - viewSize) / 2,
      y: -viewSize,
      width: viewSize,
      height: viewSize
    ))
    view.clipsToBounds = true
    view.layer.addSublayer(layer)
    containerView = view

    window.addSubview(view)

    guard let controller = AVPictureInPictureController(playerLayer: layer) else {
      NSLog("[PiP] Failed to create AVPictureInPictureController")
      return false
    }
    controller.delegate = self

    /// Автоматический PiP при уходе в фон — только когда Flutter разрешил
    /// (например, не во время трансляции)
    controller.canStartPictureInPictureAutomaticallyFromInline = isAutoPipEnabled

    pipController = controller


    /// Приложение уже в фоне: canStartPictureInPictureAutomaticallyFromInline
    /// срабатывает только на переходе в фон, поэтому PiP запускается по
    /// isPictureInPicturePossible — единому признаку готовности
    if isAutoPipEnabled && window.windowScene?.activationState != .foregroundActive {
      startPipWhenPossible()
    }

    return true
  }

  /// Запускает PiP, как только контроллер сообщит `isPictureInPicturePossible`.
  ///
  /// Надёжнее, чем статус AVPlayerItem плюс задержка: это свойство учитывает
  /// все условия готовности — элемент плеера, слой в иерархии окна,
  /// инициализацию контроллера
  private func startPipWhenPossible() {
    pipPossibleObservation?.invalidate()
    pipPossibleObservation = nil

    guard let controller = pipController else {
      NSLog("[PiP] No pipController, cannot observe isPictureInPicturePossible")
      return
    }

    /// Уже возможно — запускаем сразу
    if controller.isPictureInPicturePossible && !controller.isPictureInPictureActive {
      controller.startPictureInPicture()
      return
    }


    pipPossibleObservation = controller.observe(
      \.isPictureInPicturePossible,
      options: [.new]
    ) { [weak self] ctrl, _ in
      DispatchQueue.main.async {
        guard let self = self, self.pipController === ctrl,
              self.pipPossibleObservation != nil else { return }
        if ctrl.isPictureInPicturePossible && !ctrl.isPictureInPictureActive {
          self.pipPossibleObservation?.invalidate()
          self.pipPossibleObservation = nil
          ctrl.startPictureInPicture()
        }
      }
    }
  }

  /// Закрывает PiP, не освобождая ресурсы
  public func close() {
    pipPossibleObservation?.invalidate()
    pipPossibleObservation = nil
    guard let controller = pipController,
          controller.isPictureInPictureActive else {
      return
    }
    isClosingProgrammatically = true
    controller.stopPictureInPicture()
  }

  /// Освобождает всё, что связано с PiP
  public func dispose() {
    pipPossibleObservation?.invalidate()
    pipPossibleObservation = nil

    if let controller = pipController, controller.isPictureInPictureActive {
      controller.stopPictureInPicture()
    }
    pipController?.delegate = nil
    pipController = nil

    /// Сброс обязателен: при остановке PiP внутри dispose() делегат снимается
    /// раньше, чем приходит didStop, и флаг остался бы `true` — следующий
    /// настоящий возврат пользователя был бы подавлен
    isClosingProgrammatically = false

    detachedPlayer = nil
    playerLayer?.removeFromSuperlayer()
    playerLayer = nil

    containerView?.removeFromSuperview()
    containerView = nil
  }

  // MARK: - Фоновое воспроизведение

  /// В фоне без PiP слой отцепляется от AVPlayer: без слоя плеер становится
  /// аудио-плеером, и iOS не ставит его на паузу (при аудиосессии
  /// `.playback` и фоновом режиме `audio`)
  public func sceneDidEnterBackground() {
    // С автоматическим PiP слой обязан остаться: система сама переводит его
    // в PiP
    guard !isAutoPipEnabled else { return }

    // При активном PiP слой занят окном PiP
    if let controller = pipController, controller.isPictureInPictureActive {
      return
    }

    detachedPlayer = playerLayer?.player
    playerLayer?.player = nil
  }

  /// Возврат слоя плееру при выходе на передний план
  public func sceneWillEnterForeground() {
    guard let player = detachedPlayer else { return }

    playerLayer?.player = player
    detachedPlayer = nil
  }

  ///
  public func pictureInPictureControllerDidStartPictureInPicture(
    _ pictureInPictureController: AVPictureInPictureController
  ) {
    guard pictureInPictureController === pipController else { return }
    onStarted?()
  }

  ///
  public func pictureInPictureControllerDidStopPictureInPicture(
    _ pictureInPictureController: AVPictureInPictureController
  ) {
    guard pictureInPictureController === pipController else { return }
    isClosingProgrammatically = false
    onStopped?()
  }

  ///
  public func pictureInPictureController(
    _ pictureInPictureController: AVPictureInPictureController,
    failedToStartPictureInPictureWithError error: Error
  ) {
    NSLog("[PiP] Failed to start PiP, code=\((error as NSError).code)")
  }

  ///
  public func pictureInPictureController(
    _ pictureInPictureController: AVPictureInPictureController,
    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler
      completionHandler: @escaping (Bool) -> Void
  ) {
    /// Программное закрытие: onRestore подавляется, иначе Flutter развернул
    /// бы экран плеера без запроса пользователя. Системный крестик этот метод
    /// не зовёт, так что закрытие крестиком не затронуто
    if isClosingProgrammatically {
      /// Сброс сразу — на случай, если didStopPictureInPicture не придёт
      /// (контроллер снят в dispose() до конца остановки)
      isClosingProgrammatically = false
      completionHandler(false)
      return
    }


    /// completionHandler зовётся из колбэка Pigeon: Flutter обрабатывает
    /// onRestore (и запоминает, что видео играло, для автовозобновления) ДО
    /// того, как iOS уберёт окно PiP.
    ///
    /// Синхронный вызов ломал порядок: onRestore (канал Pigeon) и пауза
    /// AVPlayer (канал video_player) идут разными каналами, и если пауза
    /// приходила первой, флаг автовозобновления не выставлялся и видео
    /// оставалось на паузе. Так же рекомендует Apple: вызывать handler после
    /// восстановления интерфейса
    guard let onRestore else { completionHandler(false); return }
    onRestore(completionHandler)
  }
}

#endif
