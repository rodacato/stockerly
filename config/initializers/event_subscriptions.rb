Rails.application.config.after_initialize do
  # Identity — the single-user account is created by first-boot setup (FirstAdminCreated)
  EventBus.subscribe(Identity::Events::FirstAdminCreated, Identity::Handlers::CreatePortfolioOnRegistration)
  EventBus.subscribe(Identity::Events::FirstAdminCreated, Identity::Handlers::CreateAlertPreferencesOnRegistration)
  EventBus.subscribe(Identity::Events::PasswordChanged, Identity::Handlers::CreateAuditLogOnPasswordChange)
  EventBus.subscribe(Identity::Events::UserLoggedIn, Identity::Handlers::CreateAuditLogOnLogin)
  EventBus.subscribe(Identity::Events::UserLoginFailed, Identity::Handlers::CreateAuditLogOnLoginFailure)

  # Administration
  EventBus.subscribe(Identity::Events::ProfileUpdated, Identity::Handlers::CreateAuditLogOnProfileUpdate)
  EventBus.subscribe(Administration::Events::AssetCreated, Administration::Handlers::CreateAuditLogOnAssetCreation)
  EventBus.subscribe(Administration::Events::AssetCreated, MarketData::Handlers::SyncAssetOnCreation)
  EventBus.subscribe(Administration::Events::AssetCreated, MarketData::Handlers::BackfillHistoryOnAssetCreation)
  EventBus.subscribe(Administration::Events::AssetDeleted, Administration::Handlers::CreateAuditLogOnAssetDeletion)
  EventBus.subscribe(Administration::Events::CsvExported, Administration::Handlers::CreateAuditLogOnCsvExport)

  # Market Data
  EventBus.subscribe(MarketData::Events::AssetPriceUpdated, Alerts::Handlers::EvaluateAlertsOnPriceUpdate)
  # Order is load-bearing: the broadcast reads the day change off today's
  # history row (ADR-021), which RecordPriceHistory is what updates.
  EventBus.subscribe(MarketData::Events::AssetPriceUpdated, MarketData::Handlers::RecordPriceHistory)
  EventBus.subscribe(MarketData::Events::AssetPriceUpdated, MarketData::Handlers::BroadcastPriceUpdate)
  EventBus.subscribe(MarketData::Events::AssetPriceUpdated, MarketData::Handlers::RecalculateTrendScoreOnPriceUpdate)
  EventBus.subscribe(MarketData::Events::AllGatewaysFailed, MarketData::Handlers::LogAllGatewaysFailure)

  # Alerts
  EventBus.subscribe(Alerts::Events::AlertRuleTriggered, Alerts::Handlers::CreateAlertEventOnTrigger)
  EventBus.subscribe(Alerts::Events::AlertRuleTriggered, Alerts::Handlers::CreateNotificationOnAlert)

  # Notifications
  EventBus.subscribe(Notifications::Events::NotificationCreated, Notifications::Handlers::BroadcastNotification)
  EventBus.subscribe(Notifications::Events::NotificationCreated, Notifications::Handlers::SendUrgentEmail)
  EventBus.subscribe(Notifications::Events::NotificationCreated, Notifications::Handlers::SendPushNotification)

  # Trading
  EventBus.subscribe(MarketData::Events::AssetPriceUpdated, Trading::Handlers::WatchExitPricesOnPriceUpdate)
  EventBus.subscribe(Trading::Events::TradeExecuted, Trading::Handlers::RecalculateAvgCostOnTrade)
  EventBus.subscribe(Trading::Events::TradeExecuted, Trading::Handlers::LogTradeActivity)
  EventBus.subscribe(Trading::Events::TradeExecuted, Trading::Handlers::OutdateSnapshots)
  EventBus.subscribe(Trading::Events::TradeExecuted, Trading::Handlers::RebuildSnapshotsOnBackdatedTrade)
  EventBus.subscribe(Trading::Events::TradeExecuted, Trading::Handlers::FillMissingRates)
  EventBus.subscribe(Trading::Events::TradesImported, Trading::Handlers::FillMissingRates)
  EventBus.subscribe(Trading::Events::TradeUpdated, Trading::Handlers::FillMissingRates)
  EventBus.subscribe(MarketData::Events::FxHistorySynced, Trading::Handlers::FillMissingRates)
  EventBus.subscribe(Trading::Events::TradeUpdated, Trading::Handlers::LogTradeUpdate)
  EventBus.subscribe(Trading::Events::TradeDeleted, Trading::Handlers::LogTradeDelete)
  EventBus.subscribe(Trading::Events::TradeUpdated, Trading::Handlers::OutdateSnapshots)
  EventBus.subscribe(Trading::Events::TradeUpdated, Trading::Handlers::RebuildSnapshotsOnBackdatedTrade)
  EventBus.subscribe(Trading::Events::TradeDeleted, Trading::Handlers::OutdateSnapshots)
  EventBus.subscribe(Trading::Events::TradeDeleted, Trading::Handlers::RebuildSnapshotsOnBackdatedTrade)

  # News
  EventBus.subscribe(MarketData::Events::NewsSynced, MarketData::Handlers::LogNewsSync)

  # Earnings
  EventBus.subscribe(MarketData::Events::EarningsSynced, MarketData::Handlers::LogEarningsSync)

  # Market Indices

  # Sentiment
  EventBus.subscribe(MarketData::Events::FearGreedUpdated, MarketData::Handlers::LogFearGreedUpdate)

  # Dividends
  EventBus.subscribe(MarketData::Events::DividendsSynced, MarketData::Handlers::LogDividendsSync)

  # Stock Splits
  EventBus.subscribe(Trading::Events::SplitDetected, Trading::Handlers::AdjustPositionsOnSplit)

  # CETES
  EventBus.subscribe(MarketData::Events::CetesSynced, MarketData::Handlers::LogCetesSync)

  # Fundamentals
  EventBus.subscribe(MarketData::Events::AssetFundamentalsUpdated, MarketData::Handlers::LogFundamentalsUpdate)
  EventBus.subscribe(MarketData::Events::AssetFundamentalsUpdated, MarketData::Handlers::BroadcastFundamentalsUpdate)
  EventBus.subscribe(MarketData::Events::FinancialStatementsSynced, MarketData::Handlers::RecalculateFundamentalsOnStatementsSynced)

  # What companies report about their own risks: MarketData keeps it, the assistant reads it.
  EventBus.subscribe(MarketData::Events::ReportsFiled, Assistant::Handlers::ReadRisks)
  EventBus.subscribe(Assistant::Events::RisksRead, MarketData::Handlers::StoreRisks)

  # Integrations
  EventBus.subscribe(Administration::Events::IntegrationConnected, Administration::Handlers::LogIntegrationConnected)
  EventBus.subscribe(Assistant::Events::ConnectionVerified, Administration::Handlers::RecordAssistantVerification)
  EventBus.subscribe(Administration::Events::IntegrationUpdated, Administration::Handlers::LogIntegrationUpdated)
  EventBus.subscribe(Administration::Events::IntegrationUpdated, Trading::Handlers::FillMissingRates)
  EventBus.subscribe(Administration::Events::IntegrationDeleted, Administration::Handlers::LogIntegrationDeleted)
end
