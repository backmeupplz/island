{-# LANGUAGE TemplateHaskell #-}

module Island.Server.MachineService
  ( MachineServer (..)
  , MachineClient (..)
  , withMachine
  ) where

import Data.Text qualified as T
import Peculiar.Rpc qualified as Rpc
import Proto.Island.V1.Island qualified as Wire

Rpc.deriveService ''Wire.Machine

withMachine :: T.Text -> Int -> (MachineClient -> IO a) -> IO a
withMachine host port call = Rpc.withNativeClient Rpc.Plaintext host port (call . Rpc.client Rpc.defaultOptions{Rpc.deadline = Just (Rpc.seconds 15)})
