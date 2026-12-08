{-# LANGUAGE TemplateHaskell #-}

module Island.Server.HubService
  ( HubServer (..)
  , HubClient (..)
  , withHub
  , withHubAsRoot
  , withHubWatching
  ) where

import Data.Text qualified as T
import Peculiar.Rpc qualified as Rpc
import Proto.Island.V1.Island qualified as Wire

Rpc.deriveService ''Wire.Hub

withHub :: T.Text -> Int -> (HubClient -> IO a) -> IO a
withHub host port call = Rpc.withNativeClient Rpc.Plaintext host port (call . Rpc.client Rpc.defaultOptions{Rpc.deadline = Just (Rpc.seconds 15)})

withHubAsRoot :: T.Text -> Int -> (HubClient -> IO a) -> IO a
withHubAsRoot host port call =
  Rpc.connect Rpc.defaultDialing{Rpc.source = Rpc.PrivilegedPort} (Rpc.Tcp host port) (call . Rpc.client Rpc.defaultOptions{Rpc.deadline = Just (Rpc.seconds 15)} . (`Rpc.Http2` Rpc.Grpc))

-- | For a stream: no deadline, as the stream's own liveness message says the hub is still there.
withHubWatching :: T.Text -> Int -> (HubClient -> IO a) -> IO a
withHubWatching host port call = Rpc.withNativeClient Rpc.Plaintext host port (call . Rpc.client Rpc.defaultOptions{Rpc.deadline = Nothing})
