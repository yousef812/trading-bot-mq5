//+------------------------------------------------------------------+
//| TradingBot.mq5                                                   |
//| النظام الرئيسي للتداول الآلي                                     |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, Yousef"
#property link "https://github.com/yousef812"
#property version "1.0.0"
#property description "Advanced Trading Bot for GOLD and EURUSD - Fully Automated"
#property strict

#include "Include/Config.mqh"
#include "Include/Logger.mqh"
#include "Include/Indicators.mqh"
#include "Include/RiskManager.mqh"
#include "Include/Strategy.mqh"
#include "Include/PortfolioManager.mqh"

//+------------------------------------------------------------------+
// المتغيرات العامة
//+------------------------------------------------------------------+
Logger *globalLogger = NULL;
RiskManager *riskManager = NULL;
Strategy *strategyGold = NULL;
Strategy *strategyEUR = NULL;
PortfolioManager *portfolio = NULL;

datetime lastSignalTime = 0;
const int SIGNAL_COOLDOWN = 3600;  // ساعة واحدة بين الإشارات

//+------------------------------------------------------------------+
// دالة OnInit - التهيئة
//+------------------------------------------------------------------+
int OnInit()
{
    // تهيئة المتغيرات
    globalLogger = new Logger();
    riskManager = new RiskManager(globalLogger);
    strategyGold = new Strategy(globalLogger, SYMBOL_GOLD);
    strategyEUR = new Strategy(globalLogger, SYMBOL_EURUSD);
    portfolio = new PortfolioManager(globalLogger);

    // التحقق من النسخة
    globalLogger->Info("========================================");
    globalLogger->Info(EXPERT_NAME + " v" + EXPERT_VERSION + " Started");
    globalLogger->Info("Magic Number: " + IntegerToString(MAGIC_NUMBER));
    globalLogger->Info("Risk Per Trade: " + DoubleToString(RISK_PER_TRADE, 2) + "%");
    globalLogger->Info("Max Daily Loss: " + DoubleToString(MAX_DAILY_LOSS, 2) + "%");
    globalLogger->Info("========================================");

    // التحقق من الرموز
    if(!SymbolSelect(SYMBOL_GOLD, true))
        globalLogger->Warning("Failed to select " + SYMBOL_GOLD);

    if(!SymbolSelect(SYMBOL_EURUSD, true))
        globalLogger->Warning("Failed to select " + SYMBOL_EURUSD);

    return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
// دالة OnDeinit - الإيقاف
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
    globalLogger->Info("Expert Advisor Stopped - Reason: " + IntegerToString(reason));

    // حفظ الإحصائيات النهائية
    portfolio->PrintPortfolioSummary();

    // تنظيف الذاكرة
    delete globalLogger;
    delete riskManager;
    delete strategyGold;
    delete strategyEUR;
    delete portfolio;
}

//+------------------------------------------------------------------+
// دالة OnTick - التنفيذ الرئيسي
//+------------------------------------------------------------------+
void OnTick()
{
    // تحديث معلومات الحساب
    riskManager->UpdateBalance();

    // فحص ساعات التداول
    if(!IsWithinTradingHours())
        return;

    // معالجة الذهب (XAUUSD)
    ProcessSymbol(SYMBOL_GOLD, strategyGold);

    // معالجة اليورو/دولار (EURUSD)
    ProcessSymbol(SYMBOL_EURUSD, strategyEUR);

    // تحديث الصفقات المفتوحة
    UpdateOpenTrades();

    // حفظ السجل
    globalLogger->Flush();
}

//+------------------------------------------------------------------+
// معالجة رمز محدد
//+------------------------------------------------------------------+
void ProcessSymbol(string symbol, Strategy *strategy)
{
    // التحقق من إمكانية فتح صفقة جديدة
    if(!riskManager->CanOpenNewTrade(symbol))
        return;

    // الحصول على الإشارة
    int signal = strategy->GetSignal();

    if(signal == 0)
        return;  // لا توجد إشارة

    // فحص وقت الانتظار بين الإشارات
    if(TimeCurrent() - lastSignalTime < SIGNAL_COOLDOWN)
        return;

    // الحصول على معلومات الصفقة
    double bid = SymbolInfoDouble(symbol, SYMBOL_BID);
    double ask = SymbolInfoDouble(symbol, SYMBOL_ASK);
    double currentPrice = (signal == 1) ? ask : bid;

    // حساب Stop Loss و Take Profit
    double sl = riskManager->CalculateStopLoss(symbol, MAIN_TIMEFRAME, 
                                              (signal == 1) ? "BUY" : "SELL", 
                                              currentPrice);
    double tp = riskManager->CalculateTakeProfit(symbol, MAIN_TIMEFRAME,
                                                (signal == 1) ? "BUY" : "SELL",
                                                currentPrice);

    // حساب المسافات بالنقاط
    double sl_pips = riskManager->GetDistanceInPips(currentPrice, sl, symbol);
    double tp_pips = riskManager->GetDistanceInPips(currentPrice, tp, symbol);

    // التحقق من جودة الصفقة
    if(!riskManager->IsTradeQualityGood(sl_pips, tp_pips))
    {
        globalLogger->Warning(symbol + " - Poor trade quality (RRR < " + 
                            DoubleToString(MIN_REWARD_RISK_RATIO, 2) + ")");
        return;
    }

    // حساب حجم العقد
    double lot = riskManager->CalculateLotSize(symbol, sl_pips);

    if(lot <= 0)
    {
        globalLogger->Error(symbol + " - Invalid lot size calculated");
        return;
    }

    // التحقق من كفاية رأس المال
    if(!riskManager->IsCapitalSufficient(symbol, lot))
    {
        globalLogger->Warning(symbol + " - Insufficient capital for lot size: " + 
                            DoubleToString(lot, 2));
        return;
    }

    // فتح الصفقة
    string tradeType = (signal == 1) ? "BUY" : "SELL";
    bool result = portfolio->OpenTrade(symbol, tradeType, lot, currentPrice, sl, tp);

    if(result)
    {
        lastSignalTime = TimeCurrent();
        
        // طباعة معلومات الصفقة
        string tradeInfo = "\n=== TRADE OPENED ===\n";
        tradeInfo += "Symbol: " + symbol + "\n";
        tradeInfo += "Type: " + tradeType + "\n";
        tradeInfo += "Price: " + DoubleToString(currentPrice, 5) + "\n";
        tradeInfo += "Lot: " + DoubleToString(lot, 2) + "\n";
        tradeInfo += "SL: " + DoubleToString(sl, 5) + " (" + DoubleToString(sl_pips, 1) + " pips)\n";
        tradeInfo += "TP: " + DoubleToString(tp, 5) + " (" + DoubleToString(tp_pips, 1) + " pips)\n";
        tradeInfo += "RRR: " + DoubleToString(riskManager->GetRewardRiskRatio(sl_pips, tp_pips), 2) + "\n";
        tradeInfo += "Signal Strength: " + DoubleToString(strategy->GetSignalStrength(), 1) + "%\n";
        tradeInfo += "====================\n";

        globalLogger->Info(tradeInfo);
    }
}

//+------------------------------------------------------------------+
// تحديث الصفقات المفتوحة
//+------------------------------------------------------------------+
void UpdateOpenTrades()
{
    for(int i = PositionsTotal() - 1; i >= 0; i--)
    {
        if(PositionSelectByTicket(PositionGetTicket(i)))
        {
            if((ulong)PositionGetInteger(POSITION_MAGIC) == MAGIC_NUMBER)
            {
                ulong ticket = PositionGetTicket(i);
                string symbol = PositionGetString(POSITION_SYMBOL);
                
                // تطبيق Trailing Stop إذا كان مفعل
                if(USE_TRAILING_STOP)
                    UpdateTrailingStop(ticket, symbol);

                // فحص وقف الخسارة
                double currentPrice = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ?
                                    SymbolInfoDouble(symbol, SYMBOL_BID) :
                                    SymbolInfoDouble(symbol, SYMBOL_ASK);

                // تحديث التعادل
                UpdateBreakeven(ticket, symbol, currentPrice);
            }
        }
    }
}

//+------------------------------------------------------------------+
// تحديث Trailing Stop
//+------------------------------------------------------------------+
void UpdateTrailingStop(ulong ticket, string symbol)
{
    if(!PositionSelectByTicket(ticket))
        return;

    double currentPrice = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ?
                        SymbolInfoDouble(symbol, SYMBOL_BID) :
                        SymbolInfoDouble(symbol, SYMBOL_ASK);

    double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
    double currentSL = PositionGetDouble(POSITION_SL);
    double profit = PositionGetDouble(POSITION_PROFIT);

    if(PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY)
    {
        double newSL = currentPrice - TRAILING_STOP_PIPS * SymbolInfoDouble(symbol, SYMBOL_POINT);
        
        if(newSL > currentSL && profit > 0)
            riskManager->UpdateTradeOrders(ticket, newSL, PositionGetDouble(POSITION_TP));
    }
    else
    {
        double newSL = currentPrice + TRAILING_STOP_PIPS * SymbolInfoDouble(symbol, SYMBOL_POINT);
        
        if(newSL < currentSL && profit > 0)
            riskManager->UpdateTradeOrders(ticket, newSL, PositionGetDouble(POSITION_TP));
    }
}

//+------------------------------------------------------------------+
// تحديث التعادل
//+------------------------------------------------------------------+
void UpdateBreakeven(ulong ticket, string symbol, double currentPrice)
{
    if(!PositionSelectByTicket(ticket))
        return;

    double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
    double currentSL = PositionGetDouble(POSITION_SL);
    double profit = PositionGetDouble(POSITION_PROFIT);

    double breakevenPips = BREAKEVEN_AT_PIPS * SymbolInfoDouble(symbol, SYMBOL_POINT);

    if(PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY)
    {
        if(currentPrice - openPrice > breakevenPips && currentSL < openPrice)
        {
            double newSL = openPrice + SymbolInfoDouble(symbol, SYMBOL_POINT);
            riskManager->UpdateTradeOrders(ticket, newSL, PositionGetDouble(POSITION_TP));
        }
    }
    else
    {
        if(openPrice - currentPrice > breakevenPips && currentSL > openPrice)
        {
            double newSL = openPrice - SymbolInfoDouble(symbol, SYMBOL_POINT);
            riskManager->UpdateTradeOrders(ticket, newSL, PositionGetDouble(POSITION_TP));
        }
    }
}

//+------------------------------------------------------------------+
// فحص ساعات التداول المسموحة
//+------------------------------------------------------------------+
bool IsWithinTradingHours()
{
    MqlDateTime currentTime;
    TimeToStruct(TimeCurrent(), currentTime);

    // إيقاف التداول قبل نهاية الأسبوع
    if(DISABLE_FRIDAY_CLOSE && currentTime.day_of_week == 5)
    {
        if(currentTime.hour >= 20)  // بعد الساعة 20 يوم الجمعة
            return false;
    }

    // فحص ساعات التداول
    if(currentTime.hour < TRADING_START_HOUR || currentTime.hour >= TRADING_END_HOUR)
        return false;

    return true;
}

//+------------------------------------------------------------------+
// دالة مساعدة لتحديث Trailing Stop (محدثة)
//+------------------------------------------------------------------+
void riskManager::UpdateTradeOrders(ulong ticket, double newSL, double newTP)
{
    // تم تضمينها في RiskManager
}

//+------------------------------------------------------------------+
// End of TradingBot.mq5
//+------------------------------------------------------------------+
