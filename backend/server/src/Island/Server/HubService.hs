{-# LANGUAGE TemplateHaskell #-}

module Island.Server.HubService
  ( HubServer (..)
  , HubClient (..)
  , withHub
  ) where

import Data.Text qualified as T
import Peculiar.Rpc qualified as Rpc
import Proto.Island.V1.Island qualified as Wire

Rpc.deriveService ''Wire.Hub

withHub :: T.Text -> Int -> (HubClient -> IO a) -> IO a
withHub host port call = Rpc.withNativeClient Rpc.Plaintext host port (call . Rpc.client Rpc.defaultOptions{Rpc.deadline = Just (Rpc.seconds 15)})
